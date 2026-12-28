defmodule Bnana.Photos.Thumbnails do
  @moduledoc "Keep loaded tiles on disk while the gallery is open, independently of lazy row lifetimes."
  alias Bnana.Photos.API
  alias Mob.Socket

  @concurrency 4

  def columns(a), do: if(Bnana.Panes.wide?(a), do: 4, else: 2)
  def side(a), do: max(1, div(a.width - 4 * (columns(a) + 1), columns(a)))

  def init(socket) do
    # Mob only reports the iOS scroll offset from iOS 18 onward. On iOS 17
    # work through the list in order, with the same concurrency limit.
    legacy =
      :erlang.module_loaded(:mob_nif) and String.starts_with?(Mob.Device.os_version(), "17.")

    Socket.assign(socket, thumbs: %{}, fetching: MapSet.new(), top_row: 0, legacy_scroll: legacy)
  end

  def scroll(%{assigns: a} = socket, y) do
    row = max(0, floor(y / (side(a) + 4)))
    if row == a.top_row, do: socket, else: socket |> Socket.assign(:top_row, row) |> load()
  end

  def refresh(%{assigns: a} = socket, photos) do
    ids = Enum.map(photos, & &1.id)
    cached = a.thumbs |> Map.take(ids) |> Map.reject(fn {_, path} -> path == :failed end)
    socket |> Socket.assign(thumbs: cached, photos: photos) |> load()
  end

  def load(%{assigns: %{directory: nil}} = socket), do: socket

  def load(%{assigns: a} = socket) do
    free = @concurrency - MapSet.size(a.fetching)

    window(a)
    |> Enum.map(& &1.id)
    |> Enum.reject(&(Map.has_key?(a.thumbs, &1) or MapSet.member?(a.fetching, &1)))
    |> Enum.take(free)
    |> Enum.reduce(socket, fn id, socket ->
      directory = a.directory

      socket
      |> Socket.update(:fetching, &MapSet.put(&1, id))
      |> Socket.start_async({:thumb, id}, fn -> API.thumbnail(id, directory) end)
    end)
  end

  def complete(socket, id, result) do
    path =
      case result do
        {:ok, {:ok, path}} -> path
        _ -> :failed
      end

    socket
    |> Socket.update(:fetching, &MapSet.delete(&1, id))
    |> Socket.update(:thumbs, &Map.put(&1, id, path))
    |> load()
  end

  def source(%{directory: nil}, photo), do: API.image_url(photo, :thumb)

  def source(a, photo) do
    case a.thumbs[photo.id] do
      :failed -> API.image_url(photo, :thumb)
      path -> path
    end
  end

  defp window(%{legacy_scroll: true} = a), do: a.photos

  defp window(a) do
    # Prioritize the visible rows, then leave a buffer for scrolling back.
    columns = columns(a)
    first = min(a.top_row * columns, max(0, length(a.photos) - columns))
    behind = min(first, 2 * columns)
    Enum.slice(a.photos, first, 10 * columns) ++ Enum.slice(a.photos, first - behind, behind)
  end
end
