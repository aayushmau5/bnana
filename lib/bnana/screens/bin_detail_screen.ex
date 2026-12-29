defmodule Bnana.BinDetailScreen do
  @moduledoc false

  use Mob.Screen

  alias Bnana.{Actions, PhoenixClient, RemoteUI}

  @display_font :default
  @ui_font :default

  def mount(params, _session, socket) do
    record = Map.get(params, :record, %{})

    {:ok,
     socket
     |> Mob.Socket.assign(:record, record)
     |> Mob.Socket.assign(:paste_sheet, nil)}
  end

  def render(assigns) do
    paste = assigns.record
    title = paste["title"] || "Untitled paste"
    content = paste["content"] || ""
    expires = "Expires " <> RemoteUI.short_time(paste["expire_at"], "sometime")
    display_font = @display_font
    ui_font = @ui_font

    ~MOB"""
    <Column background={:background} fill_width={true} fill_height={true}>
      {Bnana.Panes.header(assigns, "Paste")}
      <Box background={:background} fill_width={true} fill_height={true} align="top">
        <Scroll id="bin_detail_scroll" background={:background}>
          <Column padding={20} fill_width={true}>
            <Text
              text={title}
              text_size={:"3xl"}
              font={display_font}
              font_weight="bold"
              text_color={:on_surface}
            />
            <Text
              text={expires}
              text_size={:xs}
              font={ui_font}
              text_color={:muted}
              padding_top={:space_xs}
            />
            <Spacer size={20} />
            <Box
              background={:surface}
              corner_radius={:radius_md}
              padding={:space_md}
              fill_width={true}
            >
              <Text
                text={content}
                text_size={:base}
                font={:mono}
                text_color={:on_surface}
                line_height={1.5}
              />
            </Box>
            <Spacer size={16} />
            <Row fill_width={true} gap={8}>
              {Actions.button("Paste actions", :paste_actions)}
              {Actions.button("Share", :share, :secondary)}
            </Row>
            <Spacer size={:space_xl} />
          </Column>
        </Scroll>
      </Box>
      {actions(assigns)}
    </Column>
    """
  end

  def handle_info({:tap, :back}, socket), do: {:noreply, Mob.Socket.pop_screen(socket)}

  def handle_info({:tap, :share}, socket) do
    {:noreply, Mob.Share.text(socket, socket.assigns.record["content"] || "")}
  end

  def handle_info({:tap, :paste_actions}, socket) do
    {:noreply, Mob.Socket.assign(socket, :paste_sheet, :actions)}
  end

  def handle_info({:dismiss, :actions}, socket), do: {:noreply, close_actions(socket)}

  def handle_info({:tap, :copy}, socket) do
    socket =
      socket
      |> close_actions()
      |> Mob.Clipboard.put(socket.assigns.record["content"] || "")
      |> Mob.Alert.toast("Copied")

    {:noreply, socket}
  end

  def handle_info({:tap, :edit}, socket) do
    params = %{kind: :edit_bin, record: socket.assigns.record}
    {:noreply, Mob.Socket.push_screen(close_actions(socket), Bnana.RemoteEditorScreen, params)}
  end

  def handle_info({:tap, :delete}, socket) do
    {:noreply, Mob.Socket.assign(socket, :paste_sheet, :confirm_delete)}
  end

  def handle_info({:tap, :cancel_delete}, socket), do: {:noreply, close_actions(socket)}

  def handle_info({:tap, :confirm_delete}, %{assigns: %{paste_sheet: :confirm_delete}} = socket) do
    PhoenixClient.request("bin", "delete", %{"id" => socket.assigns.record["id"]})
    {:noreply, close_actions(socket)}
  end

  def handle_info({:phoenix_reply, _ref, "bin", "delete", {:ok, %{"status" => "OK"}}}, socket) do
    socket = Mob.Alert.toast(socket, "Deleted")

    if socket.assigns[:embedded] do
      PhoenixClient.request("bin", "get-all")
      {:noreply, Bnana.Panes.clear(socket)}
    else
      {:noreply, Mob.Socket.pop_screen(socket)}
    end
  end

  def handle_info({:phoenix_reply, _ref, "bin", "delete", result}, socket) do
    {:noreply, Mob.Alert.toast(socket, "Delete failed: #{inspect(result)}")}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  defp close_actions(socket), do: Mob.Socket.assign(socket, :paste_sheet, nil)

  defp actions(%{paste_sheet: :confirm_delete}),
    do: Actions.confirm("Delete this paste?", :confirm_delete)

  defp actions(%{paste_sheet: :actions}) do
    Actions.sheet("Paste actions", [
      Actions.button("Copy", :copy),
      Actions.button("Edit", :edit),
      Actions.button("Delete", :delete, :error)
    ])
  end

  defp actions(_), do: []
end
