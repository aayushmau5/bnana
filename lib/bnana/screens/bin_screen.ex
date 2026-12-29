defmodule Bnana.BinScreen do
  @moduledoc "Native list of Phoenix Bin pastes."

  use Mob.Screen

  alias Bnana.{PhoenixClient, RemoteUI}

  @display_font :default

  def mount(_params, _session, socket) do
    PhoenixClient.subscribe()
    load_pastes()

    {:ok,
     socket
     |> Mob.Socket.assign(:pastes, nil)
     |> Mob.Socket.assign(:error, nil)}
  end

  def render(assigns) do
    Bnana.Panes.render(assigns, list(assigns), Bnana.BinDetailScreen, "Select a paste")
  end

  defp list(assigns) do
    content = paste_content(assigns)

    ~MOB"""
    <Column background={:background} fill_width={true} fill_height={true}>
      {RemoteUI.header("Bin", {"plus", "New paste", :new_bin})}
      <Box background={:background} fill_width={true} fill_height={true} align="top">
        <Scroll id="bin_scroll" background={:background}>
          <Column padding={20} fill_width={true}>
            {content}
            <Spacer size={:space_xl} />
          </Column>
        </Scroll>
      </Box>
    </Column>
    """
  end

  def handle_info({:tap, :back}, socket), do: {:noreply, Mob.Socket.pop_screen(socket)}

  def handle_info({:tap, :new_bin}, socket) do
    {:noreply, Mob.Socket.push_screen(socket, Bnana.RemoteEditorScreen, %{kind: :new_bin})}
  end

  def handle_info({:tap, {:open_bin, id}}, socket) do
    case Enum.find(socket.assigns.pastes || [], &(&1["id"] == id)) do
      nil ->
        {:noreply, socket}

      paste ->
        if Bnana.Panes.wide?(socket.assigns) do
          {:noreply,
           socket |> Bnana.Panes.select(:record, paste) |> Mob.Socket.assign(:paste_sheet, nil)}
        else
          {:noreply, Mob.Socket.push_screen(socket, Bnana.BinDetailScreen, %{record: paste})}
        end
    end
  end

  def handle_info({:phoenix_reply, _ref, "bin", "get-all", {:ok, pastes}}, socket) do
    {:noreply,
     socket
     |> Bnana.Panes.refresh(pastes)
     |> Mob.Socket.assign(:pastes, pastes)
     |> Mob.Socket.assign(:error, nil)}
  end

  def handle_info({:phoenix_reply, _ref, "bin", "get-all", {:error, reason}}, socket) do
    {:noreply, Mob.Socket.assign(socket, :error, "Could not load Bin: #{inspect(reason)}")}
  end

  def handle_info({:phoenix_event, event, _payload}, socket)
      when event in ["bin-created", "bin-updated", "bin-deleted"] do
    load_pastes()
    {:noreply, socket}
  end

  def handle_info({:phoenix_status, %{status: :connected}}, socket) do
    load_pastes()
    {:noreply, socket}
  end

  def handle_info(message, %{assigns: %{embedded: true}} = socket) do
    Bnana.BinDetailScreen.handle_info(message, socket)
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  def terminate(_reason, _socket) do
    PhoenixClient.unsubscribe()
    :ok
  end

  defp load_pastes, do: PhoenixClient.request("bin", "get-all")

  defp paste_content(%{pastes: nil, error: nil}), do: RemoteUI.loading("Opening Bin…")
  defp paste_content(%{error: error}) when is_binary(error), do: RemoteUI.error(error)

  defp paste_content(%{pastes: []}) do
    font = @display_font

    ~MOB(<Text text="Bin is empty." text_size={:lg} font={font} text_color={:muted} text_align="center" />)
  end

  defp paste_content(%{pastes: pastes}) do
    pastes
    |> Enum.map(fn paste ->
      title = blank_fallback(paste["title"], "Untitled paste")
      excerpt = paste["content"] |> blank_fallback("Empty paste") |> String.slice(0, 100)
      expires = RemoteUI.short_time(paste["expire_at"])
      subtitle = if expires == "", do: excerpt, else: "#{excerpt}\nExpires #{expires}"
      RemoteUI.row(title, {:open_bin, paste["id"]}, subtitle: subtitle)
    end)
    |> RemoteUI.group()
  end

  defp blank_fallback(value, fallback) when value in [nil, ""], do: fallback
  defp blank_fallback(value, _fallback), do: value
end
