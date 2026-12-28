defmodule Bnana.PhotoDetailScreen do
  @moduledoc "Swipe through Phoenix photos and serialize caption and place edits."
  use Mob.Screen

  alias Bnana.{Actions, Panes, RemoteUI}
  alias Bnana.Photos.{Account, API}
  alias Mob.Socket

  def mount(params, _, socket) do
    index = Enum.find_index(params.photos, &(&1.id == params.id))

    {:ok,
     socket
     |> Socket.assign(Map.take(params, [:parent, :photos, :signed_in]))
     |> Socket.assign(
       login: nil,
       zoom: false,
       deleting: false,
       saving: nil,
       timer: nil,
       pending: nil
     )
     |> select(index)}
  end

  def render(%{zoom: true} = a) do
    ~MOB"""
    <Column fill_width={true} fill_height={true} background={:background}>
      {RemoteUI.header(date(a.photo))}
      <Image
        zoomable={true}
        fill_width={true}
        fill_height={true}
        src={API.image_url(a.photo, :full)}
        content_mode="fit"
      />
    </Column>
    """
  end

  def render(a) do
    action =
      if a.signed_in and a.saving == nil and not a.deleting,
        do: {"trash", "Delete photo", :delete}

    ~MOB"""
    <Column fill_width={true} fill_height={true} background={:background}>
      {RemoteUI.header(date(a.photo), action)}
      {body(a)}
      {Account.sheet(a.login)}
    </Column>
    """
  end

  defp body(a) do
    if Panes.wide?(a) do
      ~MOB"""
      <Row fill_width={true} fill_height={true}>
        <Column weight={3}>
          {preview(a)}
        </Column>
        <Column weight={2}>
          <Scroll id="photo_fields">
            {controls(a)}
          </Scroll>
        </Column>
      </Row>
      """
    else
      ~MOB"""
      <Scroll id="photo_detail">
        <Column fill_width={true}>
          {preview(a)}
          {controls(a)}
        </Column>
      </Scroll>
      """
    end
  end

  defp preview(a) do
    height = if Panes.wide?(a), do: 320, else: 285

    ~MOB"""
    <Box
      fill_width={true}
      height={height}
      align="center"
      on_tap={{self(), :zoom}}
      on_swipe={{self(), :photo}}
      accessibility_label="Open zoomable photo"
      accessibility_role="button"
    >
      <Image
        src={API.image_url(a.photo, :full)}
        content_mode="fit"
        height={height}
        fill_width={true}
      />
    </Box>
    """
  end

  defp controls(a) do
    count = length(a.photos)

    ~MOB"""
    <Column fill_width={true} padding={16} gap={12}>
      <Row fill_width={true}>
        {arrow(a.index > 0, "chevron.left", "Previous photo", :previous)}
        <Column weight={1}>
          <Text
            text={"#{a.index + 1} of #{count}"}
            fill_width={true}
            text_align="center"
            text_color={:on_surface}
            font_weight="semibold"
          />
          <Text
            text={"#{a.photo.width} × #{a.photo.height}"}
            fill_width={true}
            text_align="center"
            text_color={:muted}
            text_size={14}
          />
        </Column>
        {arrow(a.index + 1 < count, "chevron.right", "Next photo", :next)}
      </Row>
      {fields(a)}
      {status(a)}
    </Column>
    """
  end

  defp arrow(true, icon, label, tag), do: RemoteUI.icon_button(icon, label, tag)
  defp arrow(false, _, _, _), do: ~MOB(<Box width={48} height={48} />)

  defp fields(%{signed_in: true} = a) do
    id = a.photo.id
    inset = :space_sm

    ~MOB"""
    <Column fill_width={true} gap={8}>
      {RemoteUI.eyebrow("Caption", inset)}
      <TextField
        id={"caption-#{id}"}
        padding={inset}
        placeholder="Add a caption"
        lines={4}
        value={a.draft.caption}
        on_change={{self(), {:caption, id}}}
      />
      {RemoteUI.eyebrow("Place", inset)}
      <TextField
        id={"place-#{id}"}
        padding={inset}
        placeholder="Add a place"
        value={a.draft.place}
        on_change={{self(), {:place, id}}}
      />
    </Column>
    """
  end

  defp fields(a) do
    ~MOB"""
    <Column fill_width={true} gap={8}>
      <Text
        text={if a.draft.caption == "", do: "No caption", else: a.draft.caption}
        text_color={:on_surface}
      />
      <Text text={a.draft.place} text_color={:muted} />
      {Actions.button("Sign In to Edit", :sign_in)}
    </Column>
    """
  end

  defp status(%{error: error} = a) when is_binary(error) do
    ~MOB"""
    <Column fill_width={true} gap={8}>
      <Text text={error} text_color={:error} />
      <Wrap spacing={8} run_spacing={8}>
        {if dirty?(a) and a.signed_in, do: Actions.button("Retry Save", :retry), else: []}
        {if dirty?(a), do: Actions.button("Discard Changes", :discard, :error), else: []}
      </Wrap>
    </Column>
    """
  end

  defp status(a) do
    text =
      cond do
        a.deleting -> "Deleting…"
        a.saving != nil -> "Saving…"
        dirty?(a) -> "Unsaved changes"
        a.saved -> "Saved"
        a.signed_in -> "Changes save automatically to your public gallery."
        true -> ""
      end

    ~MOB(<Text text={text} text_size={14} text_color={:muted} />)
  end

  def handle_back(%{assigns: %{zoom: true}} = socket),
    do: {:stay, Socket.assign(socket, :zoom, false)}

  def handle_back(%{assigns: a} = socket) do
    cond do
      a.deleting -> {:stay, socket}
      a.saving != nil -> {:stay, Socket.assign(socket, :pending, :back)}
      not dirty?(a) -> {:pop, socket}
      a.error != nil or not a.signed_in -> Actions.back(socket, true)
      true -> {:stay, navigate(socket, :back)}
    end
  end

  def handle_info({:tap, :back}, socket), do: Actions.back_button(handle_back(socket))
  def handle_info({:tap, :zoom}, socket), do: {:noreply, Socket.assign(socket, :zoom, true)}
  def handle_info({:tap, :sign_in}, socket), do: {:noreply, Account.open(socket)}
  def handle_info({:tap, :previous}, socket), do: move(socket, -1)
  def handle_info({:tap, :next}, socket), do: move(socket, 1)
  def handle_info({:swipe, :photo, :left}, socket), do: move(socket, 1)
  def handle_info({:swipe, :photo, :right}, socket), do: move(socket, -1)
  def handle_info({:tap, :retry}, socket), do: {:noreply, save(socket)}

  def handle_info(
        {:tap, :delete},
        %{assigns: %{signed_in: true, deleting: false, saving: nil}} = socket
      ) do
    {:noreply,
     Mob.Alert.alert(cancel_timer(socket),
       title: "Delete this photo from your website?",
       buttons: [
         [label: "Cancel", style: :cancel, action: :keep],
         [label: "Delete", style: :destructive, action: :delete]
       ]
     )}
  end

  def handle_info({:alert, :keep}, socket), do: {:noreply, save(socket)}

  def handle_info(
        {:alert, :delete},
        %{assigns: %{signed_in: true, deleting: false, saving: nil}} = socket
      ) do
    id = socket.assigns.photo.id

    {:noreply,
     socket
     |> cancel_timer()
     |> Socket.assign(deleting: true, error: nil)
     |> Socket.start_async(:delete, fn -> API.delete(id) end)}
  end

  def handle_info({:tap, :discard}, socket) do
    {:noreply,
     Mob.Alert.alert(socket,
       title: "Discard unsaved changes?",
       buttons: [
         [label: "Keep editing", style: :cancel],
         [label: "Discard", style: :destructive, action: :reset]
       ]
     )}
  end

  def handle_info({:alert, :reset}, socket), do: {:noreply, select(socket, socket.assigns.index)}
  def handle_info({:alert, :discard}, socket), do: {:noreply, Socket.pop_screen(socket)}

  def handle_info(
        {:change, {key, id}, value},
        %{assigns: %{photo: %{id: id}, signed_in: true, deleting: false}} = socket
      )
      when key in [:caption, :place] do
    draft = Map.put(socket.assigns.draft, key, value)
    socket = socket |> cancel_timer() |> Socket.assign(draft: draft, saved: false, error: nil)
    token = make_ref()
    timer = Process.send_after(self(), {:save, token}, 600)
    {:noreply, Socket.assign(socket, :timer, {token, timer})}
  end

  def handle_info({:save, token}, %{assigns: %{timer: {token, _}}} = socket),
    do: {:noreply, save(socket)}

  def handle_info(message, socket), do: {:noreply, Account.handle(message, socket)}

  def handle_async(:login, result, socket) do
    socket = Account.result(result, socket)
    if socket.assigns.signed_in, do: send(socket.assigns.parent, {:photo_session, true})
    {:noreply, if(socket.assigns.signed_in, do: save(socket), else: socket)}
  end

  def handle_async(:delete, {:ok, :ok}, socket) do
    send(socket.assigns.parent, {:photo_deleted, socket.assigns.photo.id})
    {:noreply, Socket.pop_screen(socket)}
  end

  def handle_async(:save, {:ok, {:ok, photo}}, %{assigns: a} = socket) do
    send(a.parent, {:photo_updated, photo})
    # Edits typed during the PATCH belong to the next request.
    draft = if a.draft == a.saving, do: details(photo), else: a.draft

    socket =
      Socket.assign(socket,
        photo: photo,
        photos: List.replace_at(a.photos, a.index, photo),
        draft: draft,
        saving: nil,
        saved: true
      )

    cond do
      dirty?(socket.assigns) and a.timer != nil and a.pending == nil -> {:noreply, socket}
      dirty?(socket.assigns) -> {:noreply, save(socket)}
      true -> {:noreply, finish(socket)}
    end
  end

  def handle_async(_, {:ok, {:error, reason}}, socket), do: failure(socket, reason)
  def handle_async(_, _, socket), do: failure(socket, :network)

  defp failure(socket, reason) do
    if reason == :expired, do: send(socket.assigns.parent, {:photo_session, false})

    {:noreply,
     socket
     |> cancel_timer()
     |> Socket.assign(
       saving: nil,
       deleting: false,
       pending: nil,
       error: API.message(reason),
       signed_in: reason != :expired
     )}
  end

  defp move(%{assigns: a} = socket, step) do
    index = a.index + step

    if index >= 0 and index < length(a.photos) and not a.deleting and
         not (dirty?(a) and (a.error != nil or not a.signed_in)) do
      {:noreply, navigate(socket, index)}
    else
      {:noreply, socket}
    end
  end

  defp navigate(socket, target) do
    socket = Socket.assign(socket, :pending, target)

    if dirty?(socket.assigns) or socket.assigns.saving != nil,
      do: save(socket),
      else: finish(socket)
  end

  defp finish(%{assigns: %{pending: :back}} = socket), do: Socket.pop_screen(socket)
  defp finish(%{assigns: %{pending: nil}} = socket), do: socket
  defp finish(socket), do: select(socket, socket.assigns.pending)

  defp select(socket, index) do
    photo = Enum.at(socket.assigns.photos, index)

    socket
    |> cancel_timer()
    |> Socket.assign(
      photo: photo,
      index: index,
      draft: details(photo),
      error: nil,
      pending: nil,
      saved: false
    )
  end

  defp save(socket) do
    socket = cancel_timer(socket)
    %{photo: %{id: id}, draft: draft} = a = socket.assigns

    if a.signed_in and a.saving == nil and not a.deleting and dirty?(a) do
      socket
      |> Socket.assign(saving: draft, error: nil)
      |> Socket.start_async(:save, fn -> API.update(id, draft) end)
    else
      socket
    end
  end

  defp cancel_timer(socket) do
    if socket.assigns.timer, do: Process.cancel_timer(elem(socket.assigns.timer, 1))
    Socket.assign(socket, :timer, nil)
  end

  defp dirty?(a), do: a.draft != details(a.photo)
  defp details(photo), do: Map.take(photo, [:caption, :place])

  defp date(photo) do
    day = String.slice(photo.taken_at, 0, 10)

    case Date.from_iso8601(day) do
      {:ok, date} -> Calendar.strftime(date, "%b %-d, %Y")
      _ -> day
    end
  end
end
