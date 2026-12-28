defmodule Bnana.PhotosScreen do
  @moduledoc "Browse the public gallery and publish selected photos to Phoenix."
  use Mob.Screen

  alias Bnana.{Actions, PhotoDetailScreen, RemoteUI}
  alias Bnana.Photos.{Account, API, Input, Thumbnails}
  alias Mob.Socket

  def mount(_params, _session, socket) do
    directory =
      Path.join(System.tmp_dir!(), "photos-" <> Base.url_encode64(:crypto.strong_rand_bytes(16)))

    staging = if File.mkdir(directory) == :ok, do: directory

    {:ok,
     socket
     |> Socket.assign(
       photos: [],
       signed_in: false,
       login: nil,
       error: nil,
       width: 320,
       directory: staging,
       preparing: false,
       files: [],
       failed: [],
       upload: nil,
       stop: false,
       loading: false,
       logging_out: false,
       pulled: false
     )
     |> Thumbnails.init()
     |> refresh()}
  end

  def terminate(_, %{assigns: %{directory: dir}}) when is_binary(dir) do
    File.rm_rf(dir)
    :ok
  end

  def terminate(_, _), do: :ok

  def render(a) do
    side = Thumbnails.side(a)
    rows = a.photos |> Enum.chunk_every(Thumbnails.columns(a)) |> Enum.map(&row(&1, side, a))
    options = unless busy?(a), do: options_menu(a.signed_in)

    ~MOB"""
    <Column background={:background} fill_width={true} fill_height={true}>
      {RemoteUI.header("Photos", options, subtitle(a))}
      {input(a)}
      {selection(a)}
      {if a.error, do: notice(a.error, :error), else: []}
      {if a.photos == [] and not a.loading and is_nil(a.error), do: notice("No photos yet."), else: []}
      <Scroll
        id="photos_grid"
        lazy={true}
        on_scroll={{self(), :photos, [throttle: 100]}}
        background={:background}
      >
        <Column fill_width={true} padding={4} gap={4}>
          {rows}
        </Column>
      </Scroll>
      {Account.sheet(a.login)}
    </Column>
    """
  end

  defp options_menu(signed_in) do
    account =
      if signed_in do
        %{
          title: "Sign Out",
          icon: "rectangle.portrait.and.arrow.right",
          action: :logout,
          destructive: true
        }
      else
        %{title: "Sign In", icon: "person.crop.circle", action: :sign_in}
      end

    Mob.UI.native_view(Bnana.MoreMenu,
      id: :photo_options,
      label: "Photo options",
      items: [%{title: "Refresh", icon: "arrow.clockwise", action: :refresh}, account]
    )
  end

  defp input(%{directory: nil}), do: notice("Couldn’t prepare storage for uploads.", :error)

  defp input(a),
    do:
      Mob.UI.native_view(Input,
        id: :photo_input,
        directory: a.directory,
        disabled: a.files != [] or a.loading or a.logging_out
      )

  defp subtitle(%{loading: true}), do: "Loading…"
  defp subtitle(%{preparing: true}), do: "Preparing photos…"
  defp subtitle(%{logging_out: true}), do: "Signing out…"
  defp subtitle(%{pulled: true}), do: "Release to refresh"
  defp subtitle(%{photos: []}), do: nil
  defp subtitle(%{photos: [_]}), do: "1 photo"
  defp subtitle(a), do: "#{length(a.photos)} photos"

  defp notice(text, color \\ :muted) do
    ~MOB(<Text text={text} text_size={14} text_color={color} padding={10} />)
  end

  defp row(photos, side, a) do
    tiles =
      Enum.map(photos, fn photo ->
        label = if photo.caption == "", do: "No caption", else: photo.caption

        ~MOB"""
        <Box
          id={"photo-#{photo.id}"}
          width={side}
          height={side}
          background={:surface}
          align="top_trailing"
          on_tap={{self(), {:view, photo.id}}}
          accessibility_label={label}
          accessibility_role="button"
        >
          {thumbnail(Thumbnails.source(a, photo), side)}
          {if photo.caption == "", do: badge(), else: []}
        </Box>
        """
      end)

    ~MOB"""
    <Row gap={4}>
      {tiles}
    </Row>
    """
  end

  defp thumbnail(nil, _side), do: []

  defp thumbnail(src, side) do
    ~MOB(<Image src={src} width={side} height={side} content_mode="fill" />)
  end

  defp badge do
    ~MOB"""
    <Box fill_width={false} padding={6}>
      <Box
        fill_width={false}
        background={0xAA000000}
        corner_radius={:radius_pill}
        padding_left={8}
        padding_right={8}
        padding_top={4}
        padding_bottom={4}
      >
        <Text text="No caption" text_size={11} text_color={:on_surface} font_weight="medium" />
      </Box>
    </Box>
    """
  end

  defp selection(%{files: []}), do: []

  defp selection(%{upload: nil} = a) do
    count = length(a.files)
    label = if a.signed_in, do: "Publish #{count}", else: "Sign In to Publish"

    ~MOB"""
    <Column fill_width={true} padding={12} gap={6} background={:surface}>
      <Text
        text={"#{count} selected · Public on your website · GPS removed"}
        text_color={:muted}
        text_size={14}
      />
      <Row gap={8}>
        {Actions.button(label, if(a.signed_in, do: :publish, else: :sign_in))}
        {Actions.button("Cancel", :clear)}
      </Row>
    </Column>
    """
  end

  defp selection(%{upload: %{index: index, total: total, percent: percent}} = a)
       when is_integer(index) and is_integer(total) do
    label = if percent == 100, do: "Processing", else: "Uploading"

    ~MOB"""
    <Row fill_width={true} padding={10}>
      <Text text={"#{label} #{index} of #{total} · #{percent}%"} text_color={:on_surface} />
      <Spacer />
      {if index < total, do: Actions.button(if(a.stop, do: "Stopping…", else: "Stop after this"), :stop), else: []}
    </Row>
    """
  end

  def handle_back(%{assigns: %{upload: upload}} = socket) when not is_nil(upload),
    do: {:stay, Socket.assign(socket, :stop, true)}

  def handle_back(%{assigns: %{logging_out: true}} = socket), do: {:stay, socket}
  def handle_back(socket), do: {:pop, socket}

  def handle_info({:tap, :back}, socket), do: Actions.back_button(handle_back(socket))

  def handle_info({:tap, :refresh}, socket), do: {:noreply, refresh(socket)}

  def handle_info({:scroll, :photos, %{phase: :ended} = event}, socket) do
    socket = Thumbnails.scroll(socket, Map.get(event, :y, 0))
    socket = if socket.assigns.pulled, do: refresh(socket), else: socket
    {:noreply, Socket.assign(socket, :pulled, false)}
  end

  def handle_info({:scroll, :photos, %{y: y}}, socket) when y < -80,
    do: {:noreply, Socket.assign(socket, :pulled, true)}

  def handle_info({:scroll, :photos, %{y: y}}, socket),
    do: {:noreply, Thumbnails.scroll(socket, y)}

  def handle_info({:mob_size_class_changed, _}, socket), do: {:noreply, Thumbnails.load(socket)}

  def handle_info({:tap, {:view, id}}, %{assigns: a} = socket) do
    if busy?(a) or a.preparing or not Enum.any?(a.photos, &(&1.id == id)) do
      {:noreply, socket}
    else
      {:noreply,
       Socket.push_screen(socket, PhotoDetailScreen, %{
         photos: a.photos,
         id: id,
         parent: self(),
         signed_in: a.signed_in
       })}
    end
  end

  def handle_info({:photo_updated, photo}, socket), do: {:noreply, replace(socket, photo)}

  def handle_info({:photo_deleted, id}, %{assigns: a} = socket) do
    if is_binary(a.thumbs[id]), do: File.rm(a.thumbs[id])
    {:noreply, Thumbnails.refresh(socket, Enum.reject(a.photos, &(&1.id == id)))}
  end

  def handle_info({:photo_session, value}, socket),
    do: {:noreply, Socket.assign(socket, :signed_in, value)}

  def handle_info({:tap, :sign_in}, socket),
    do: {:noreply, if(busy?(socket.assigns), do: socket, else: Account.open(socket))}

  def handle_info({:tap, :logout}, socket) do
    if busy?(socket.assigns) do
      {:noreply, socket}
    else
      {:noreply,
       socket
       |> Socket.assign(logging_out: true, error: nil)
       |> Socket.start_async(:logout, &API.logout/0)}
    end
  end

  def handle_info({:photo_input, "width", %{"points" => width}}, socket)
      when is_integer(width) and width > 0,
      do: {:noreply, Socket.assign(socket, :width, width)}

  def handle_info({:photo_input, "preparing", _}, socket),
    do: {:noreply, Socket.assign(socket, preparing: true, error: nil)}

  def handle_info({:photo_input, "failed", %{"reason" => message}}, socket),
    do: {:noreply, Socket.assign(socket, preparing: false, error: message)}

  def handle_info(
        {:photo_input, "ready", %{"names" => names}},
        %{assigns: %{files: [], directory: dir}} = socket
      )
      when is_list(names) and length(names) in 1..10 and is_binary(dir) do
    if Enum.all?(names, &(is_binary(&1) and Regex.match?(~r/\A[0-9a-fA-F-]{36}\.jpg\z/, &1))) do
      {:noreply,
       Socket.assign(socket, preparing: false, files: Enum.map(names, &Path.join(dir, &1)))}
    else
      {:noreply, Socket.assign(socket, preparing: false, error: API.message(:file))}
    end
  end

  def handle_info({:tap, :clear}, %{assigns: %{upload: nil}} = socket) do
    Enum.each(socket.assigns.files, &File.rm/1)
    {:noreply, Socket.assign(socket, files: [], error: nil)}
  end

  def handle_info({:tap, :publish}, %{assigns: %{signed_in: true, files: [_ | _]} = a} = socket) do
    if busy?(a) do
      {:noreply, socket}
    else
      {:noreply, socket |> Socket.assign(error: nil, stop: false) |> upload(1, length(a.files))}
    end
  end

  def handle_info({:tap, :stop}, socket), do: {:noreply, Socket.assign(socket, :stop, true)}

  def handle_info(
        {:progress, ref, percent},
        %{assigns: %{upload: %{ref: ref} = upload}} = socket
      ),
      do: {:noreply, Socket.assign(socket, :upload, %{upload | percent: percent})}

  def handle_info(message, socket), do: {:noreply, Account.handle(message, socket)}

  def handle_async(:login, result, socket), do: {:noreply, Account.result(result, socket)}

  def handle_async({:thumb, id}, result, socket),
    do: {:noreply, Thumbnails.complete(socket, id, result)}

  def handle_async(name, {:exit, _}, socket),
    do: handle_async(name, {:ok, {:error, :network}}, socket)

  def handle_async(:load, {:ok, {signed_in, result}}, socket) when is_boolean(signed_in) do
    socket = Socket.assign(socket, loading: false, signed_in: signed_in)

    case result do
      {:ok, photos} -> {:noreply, Thumbnails.refresh(socket, photos)}
      {:error, reason} -> {:noreply, Socket.assign(socket, :error, API.message(reason))}
    end
  end

  def handle_async(:load, _, socket),
    do: {:noreply, Socket.assign(socket, loading: false, error: API.message(:network))}

  def handle_async(:logout, {:ok, result}, socket) do
    error =
      case result do
        :ok -> nil
        {:error, reason} -> API.message(reason)
      end

    {:noreply,
     Socket.assign(socket,
       logging_out: false,
       signed_in: result == {:error, :keychain},
       error: error
     )}
  end

  def handle_async(
        :upload,
        {:ok, result},
        %{assigns: %{files: [path | rest], upload: job}} = socket
      ) do
    socket =
      case result do
        {:ok, photo} ->
          File.rm(path)
          replace(socket, photo)

        {:error, reason} ->
          Socket.assign(socket,
            failed: [path | socket.assigns.failed],
            error: API.message(reason),
            signed_in: reason != :expired
          )
      end

    a = socket.assigns

    if rest == [] or a.stop or not a.signed_in do
      remaining = Enum.reverse(a.failed, rest)
      socket = Socket.assign(socket, upload: nil, files: remaining, failed: [], stop: false)
      published = job.total - length(remaining)

      {:noreply,
       if(published > 0, do: Mob.Alert.toast(socket, "#{published} published"), else: socket)}
    else
      {:noreply, socket |> Socket.assign(:files, rest) |> upload(job.index + 1, job.total)}
    end
  end

  defp upload(socket, index, total) do
    owner = self()
    ref = make_ref()
    [path | _] = socket.assigns.files

    socket
    |> Socket.assign(:upload, %{index: index, total: total, ref: ref, percent: 0})
    |> Socket.start_async(:upload, fn -> API.upload(path, &send(owner, {:progress, ref, &1})) end)
  end

  defp busy?(a), do: a.loading or a.logging_out or a.upload != nil or a.login != nil

  defp refresh(socket) do
    if busy?(socket.assigns) do
      socket
    else
      socket
      |> Socket.assign(loading: true, error: nil)
      |> Socket.start_async(:load, fn -> {API.signed_in?(), API.list()} end)
    end
  end

  defp replace(socket, photo) do
    photos = Enum.reject(socket.assigns.photos, &(&1.id == photo.id))
    photos = Enum.sort_by([photo | photos], &{&1.taken_at, &1.id}, :desc)
    socket |> Socket.assign(:photos, photos) |> Thumbnails.load()
  end
end
