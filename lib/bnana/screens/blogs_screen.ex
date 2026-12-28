defmodule Bnana.BlogsScreen do
  @moduledoc "Lists in-progress blog drafts and resumes their editor."
  use Mob.Screen

  alias Bnana.{Actions, Blogs, PhoenixClient, RemoteUI}

  @display_font :default
  @italic_font :italic
  @ui_font :default

  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> Mob.Socket.assign(:drafts, Blogs.list_drafts())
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
            {drafts}
            <Spacer size={:space_xl} />
          </Column>
        </Scroll>
      </Box>
      {actions(assigns)}
    </Column>
    """
  end

  def handle_info({:tap, {:actions, id}}, socket),
    do: {:noreply, Mob.Socket.assign(socket, :action_id, id)}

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

  def handle_info({:tap, {:share_draft, id}}, socket) do
    {:noreply, Actions.await_presenter(close_actions(socket), id)}
  end

  def handle_info({:bnana_presenter, :busy}, socket),
    do: {:noreply, Mob.Alert.toast(socket, "Could not open sharing")}

  def handle_info({:bnana_presenter, :ready}, %{assigns: %{pending_presentation: id}} = socket) do
    socket = Mob.Socket.assign(socket, :pending_presentation, nil)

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

  def handle_info({:tap, {:save_to_bin, id}}, socket) do
    case Enum.find(socket.assigns.drafts, &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      draft ->
        PhoenixClient.request("bin", "new", %{
          "title" => display_title(draft.title),
          "content" => draft.body || "",
          "expire" => %{"time" => 7, "unit" => "day"}
        })

        {:noreply, Mob.Alert.toast(close_actions(socket), "Saving to Bin…")}
    end
  end

  def handle_info({:tap, {:delete_draft, id}}, socket) do
    {:noreply, Mob.Socket.assign(socket, :pending_delete, id)}
  end

  def handle_info({:tap, {:confirm_delete, id}}, socket) do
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

  defp actions(%{pending_delete: id}) when not is_nil(id),
    do: Actions.confirm("Delete this draft?", {:confirm_delete, id})

  defp actions(%{action_id: id}) when not is_nil(id) do
    Actions.sheet("Draft actions", [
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
    status = "Draft · #{relative_time(draft.updated_at)}"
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
