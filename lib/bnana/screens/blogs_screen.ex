defmodule Bnana.BlogsScreen do
  @moduledoc "Lists in-progress blog drafts and resumes their editor."
  use Mob.Screen

  alias Bnana.{Actions, Blogs, PhoenixClient, RemoteUI}

  @display_font :default
  @italic_font :italic
  @ui_font :default

  def mount(_params, _session, socket) do
    Blogs.Sync.subscribe()

    {:ok,
     socket
     |> Mob.Socket.assign(:drafts, Blogs.list_drafts())
     |> Mob.Socket.assign(online: false, remote: nil, request: nil)
     |> close_actions()}
  end

  def render(assigns) do
    drafts = draft_collection(assigns.drafts)

    ~MOB"""
    <Column background={:background} fill_width={true} fill_height={true}>
      {RemoteUI.header("Blogs", {"square.and.pencil", "New draft", :create_draft})}
      <Box background={:background} fill_width={true} fill_height={true} align="top">
        <Scroll id="blogs_scroll" background={:background}>
          <Column padding={20} fill_width={true}>
            {remote_picker(assigns)}
            <Spacer size={16} />
            {drafts}
            <Spacer size={:space_xl} />
          </Column>
        </Scroll>
      </Box>
      {actions(assigns)}
    </Column>
    """
  end

  def handle_info({:blog_online, online}, socket) do
    socket = if online, do: socket, else: Mob.Socket.assign(socket, remote: nil, request: nil)
    {:noreply, Mob.Socket.assign(socket, :online, online)}
  end

  def handle_info({:blog_updated, _}, socket) do
    {:noreply, Mob.Socket.assign(socket, :drafts, Blogs.list_drafts())}
  end

  def handle_info({:tap, {:sync, id, enabled}}, %{assigns: %{action_id: id}} = socket) do
    case Blogs.set_sync(id, enabled) do
      {:ok, _} ->
        message =
          cond do
            not enabled -> "Sync stopped. The Phoenix copy is unchanged."
            socket.assigns.online -> "Syncing with Phoenix…"
            true -> "Will sync when connected to Phoenix"
          end

        {:noreply, Mob.Alert.toast(reload(socket), message)}

      {:error, _} ->
        {:noreply, Mob.Alert.toast(socket, "Could not change sync settings")}
    end
  end

  def handle_info({:tap, :browse}, %{assigns: %{online: false}} = socket) do
    {:noreply, Mob.Alert.toast(socket, "Connect to Phoenix first")}
  end

  def handle_info({:tap, :browse}, socket) do
    ref = PhoenixClient.request("blogs", "get-all")
    {:noreply, Mob.Socket.assign(socket, request: ref, remote: :loading)}
  end

  def handle_info({:tap, :close_picker}, socket) do
    {:noreply, Mob.Socket.assign(socket, remote: nil, request: nil)}
  end

  def handle_info({:tap, {:import, id}}, %{assigns: %{remote: drafts}} = socket)
      when is_list(drafts) do
    if Enum.any?(drafts, &(&1["id"] == id)) do
      ref = PhoenixClient.request("blogs", "get", %{"id" => id})
      {:noreply, Mob.Socket.assign(socket, request: ref, remote: :loading)}
    else
      {:noreply, socket}
    end
  end

  def handle_info(
        {:phoenix_reply, ref, "blogs", "get-all", {:ok, %{"drafts" => drafts}}},
        %{assigns: %{request: ref}} = socket
      ) do
    linked = MapSet.new(socket.assigns.drafts, & &1.remote_id)
    available = Enum.reject(drafts, &MapSet.member?(linked, &1["id"]))
    {:noreply, Mob.Socket.assign(socket, request: nil, remote: available)}
  end

  def handle_info(
        {:phoenix_reply, ref, "blogs", "get", {:ok, data}},
        %{assigns: %{request: ref}} = socket
      ) do
    socket = Mob.Socket.assign(socket, request: nil, remote: nil)

    with %{} = snapshot <- Blogs.snapshot(data),
         {:ok, draft} <- Blogs.import_remote(snapshot) do
      handle_info({:tap, {:open_draft, draft.id}}, reload(socket))
    else
      _ -> {:noreply, Mob.Alert.toast(socket, "Could not import this draft")}
    end
  end

  def handle_info({:phoenix_reply, ref, "blogs", _, _}, %{assigns: %{request: ref}} = socket) do
    socket = Mob.Socket.assign(socket, request: nil, remote: nil)
    {:noreply, Mob.Alert.toast(socket, "Could not load Phoenix drafts")}
  end

  def handle_info({:tap, {:actions, id}}, socket) do
    {:noreply, Mob.Socket.assign(socket, :action_id, id)}
  end

  def handle_info({:dismiss, :actions}, socket), do: {:noreply, close_actions(socket)}

  def handle_info({:tap, :back}, socket) do
    {:noreply, Mob.Socket.pop_screen(socket)}
  end

  def handle_info({:tap, :create_draft}, socket) do
    case Blogs.create_draft() do
      {:ok, draft} ->
        {:noreply,
         Mob.Socket.push_screen(socket, Bnana.BlogEditorScreen, %{
           draft_id: draft.id,
           parent: self()
         })}

      {:error, _changeset} ->
        {:noreply, Mob.Alert.toast(socket, "Could not create the draft")}
    end
  end

  def handle_info({:tap, {:open_draft, id}}, socket) do
    {:noreply,
     Mob.Socket.push_screen(socket, Bnana.BlogEditorScreen, %{draft_id: id, parent: self()})}
  end

  def handle_info({:tap, {:share_draft, id}}, %{assigns: %{action_id: id}} = socket) do
    # Mob presents from the topmost controller. Keep the sheet mounted while
    # iOS opens sharing so it doesn't race a dismissal animation.
    with draft when not is_nil(draft) <- Enum.find(socket.assigns.drafts, &(&1.id == id)),
         {:ok, path} <- Blogs.export_markdown(draft, Mob.Storage.dir(:cache)) do
      {:noreply,
       Mob.Share.file(socket, path, mime: "text/markdown", title: display_title(draft.title))}
    else
      _ -> {:noreply, Mob.Alert.toast(socket, "Could not export this draft")}
    end
  end

  def handle_info({:mob_share, :error, _}, socket),
    do: {:noreply, Mob.Alert.toast(socket, "Could not share this draft")}

  def handle_info({:tap, {:save_to_bin, id}}, %{assigns: %{action_id: id}} = socket) do
    socket = close_actions(socket)

    case Enum.find(socket.assigns.drafts, &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      draft ->
        PhoenixClient.request("bin", "new", %{
          "title" => display_title(draft.title),
          "content" => draft.body || "",
          "expire" => %{"time" => 7, "unit" => "day"}
        })

        {:noreply, Mob.Alert.toast(socket, "Saving to Bin…")}
    end
  end

  def handle_info({:tap, {:delete_draft, id}}, %{assigns: %{action_id: id}} = socket) do
    {:noreply, Mob.Socket.assign(socket, action_id: nil, pending_delete: id)}
  end

  def handle_info({:tap, {:confirm_delete, id}}, %{assigns: %{pending_delete: id}} = socket) do
    case Enum.find(socket.assigns.drafts, &(&1.id == id)) do
      nil -> :ok
      draft -> Blogs.delete_draft(draft)
    end

    {:noreply, reload(socket)}
  end

  def handle_info({:tap, :cancel_delete}, socket) do
    {:noreply, close_actions(socket)}
  end

  def handle_info({:phoenix_reply, _ref, "bin", "new", {:ok, %{"status" => "ERROR"}}}, socket) do
    {:noreply, Mob.Alert.toast(socket, "Could not save to Bin")}
  end

  def handle_info({:phoenix_reply, _ref, "bin", "new", {:ok, _response}}, socket) do
    {:noreply, Mob.Alert.toast(socket, "Saved to Bin")}
  end

  def handle_info({:phoenix_reply, _ref, "bin", "new", {:error, _reason}}, socket) do
    {:noreply, Mob.Alert.toast(socket, "Could not save to Bin")}
  end

  def handle_info(:refresh_drafts, socket), do: {:noreply, reload(socket)}
  def handle_info(_message, socket), do: {:noreply, socket}

  defp close_actions(socket), do: Mob.Socket.assign(socket, pending_delete: nil, action_id: nil)

  defp reload(socket) do
    socket
    |> Mob.Socket.assign(:drafts, Blogs.list_drafts())
    |> close_actions()
  end

  defp remote_picker(%{remote: nil}),
    do: RemoteUI.group([RemoteUI.row("Import from Phoenix", :browse)])

  defp remote_picker(%{remote: remote}) do
    rows =
      case remote do
        :loading ->
          [RemoteUI.loading("Loading drafts…")]

        [] ->
          [RemoteUI.eyebrow("No other drafts on Phoenix")]

        drafts ->
          Enum.map(
            drafts,
            &RemoteUI.row(display_title(&1["title"]), {:import, &1["id"]},
              detail: "Import & sync"
            )
          )
      end

    RemoteUI.group([RemoteUI.row("Phoenix drafts", :close_picker, detail: "Close") | rows])
  end

  defp draft_collection([]) do
    italic_font = @italic_font

    ~MOB"""
    <Box background={:surface} corner_radius={:radius_md} padding={:space_lg} fill_width={true}>
      <Text
        text="No drafts yet."
        text_size={:lg}
        text_color={:muted}
        font={italic_font}
        text_align="center"
      />
    </Box>
    """
  end

  defp draft_collection(drafts), do: RemoteUI.group(Enum.map(drafts, &draft_card/1))

  defp draft_card(draft) do
    ~MOB"""
    <Row fill_width={true} padding_right={4}>
      <Column weight={1}>
        {draft_open_target(draft)}
      </Column>
      {RemoteUI.icon_button("ellipsis.circle", "Draft actions", {:actions, draft.id})}
    </Row>
    """
  end

  defp actions(%{pending_delete: id, drafts: drafts}) when not is_nil(id) do
    title =
      if Enum.any?(drafts, &(&1.id == id && &1.remote_id != nil)),
        do: "Delete this device’s copy?",
        else: "Delete this draft?"

    Actions.confirm(title, {:confirm_delete, id})
  end

  defp actions(%{action_id: id, drafts: drafts}) when not is_nil(id) do
    draft = Enum.find(drafts, &(&1.id == id))
    label = if draft.sync_enabled, do: "Stop syncing", else: "Sync with Phoenix"

    Actions.sheet("Draft actions", [
      Actions.button(label, {:sync, id, !draft.sync_enabled}),
      Actions.button("Save to bin", {:save_to_bin, id}, :primary, "save_to_bin_#{id}"),
      Actions.button("Share Markdown", {:share_draft, id}, :secondary),
      Actions.button("Delete", {:delete_draft, id}, :error)
    ])
  end

  defp actions(_), do: []

  defp draft_open_target(draft) do
    id = "open_draft_#{draft.id}"
    tap = {self(), {:open_draft, draft.id}}

    ~MOB"""
    <Box id={id} padding={16} fill_width={true} on_tap={tap}>
      <Row fill_width={true}>
        {draft_copy(draft)}
      </Row>
    </Box>
    """
  end

  defp draft_copy(draft) do
    display_font = @display_font
    ui_font = @ui_font
    title = display_title(draft.title)
    status = "#{Blogs.status(draft)} · #{relative_time(draft.updated_at)}"
    body = excerpt(draft.body)

    ~MOB"""
    <Column weight={1}>
      <Text
        text={title}
        text_size={:lg}
        text_color={:on_surface}
        font={display_font}
        font_weight="semibold"
      />
      <Text
        text={status}
        text_size={:xs}
        text_color={:primary}
        font={ui_font}
        padding_top={:space_xs}
      />
      <Text text={body} text_size={:sm} text_color={:muted} font={:reading} padding_top={:space_xs} />
    </Column>
    """
  end

  defp display_title(title) when title in [nil, ""], do: "Untitled draft"
  defp display_title(title), do: title

  defp excerpt(body) when body in [nil, ""], do: "Empty draft"

  defp excerpt(body) do
    body
    |> String.replace(~r/[#*_>`\[\]()\n]+/, " ")
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
    |> String.slice(0, 90)
  end

  defp relative_time(nil), do: "just now"

  defp relative_time(updated_at) do
    seconds = max(DateTime.diff(DateTime.utc_now(), updated_at, :second), 0)

    cond do
      seconds < 60 -> "just now"
      seconds < 3_600 -> "#{div(seconds, 60)}m ago"
      seconds < 86_400 -> "#{div(seconds, 3_600)}h ago"
      true -> "#{div(seconds, 86_400)}d ago"
    end
  end
end
