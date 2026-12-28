defmodule Bnana.Panes do
  @moduledoc "Keeps a list mounted beside its reader on regular-width windows."

  import Mob.Sigil
  alias Mob.Socket

  def wide?(%{size_class: {:regular, _}}), do: true
  def wide?(_), do: false

  def render(assigns, list, screen, hint) do
    if wide?(assigns) do
      detail =
        if assigns[:embedded] do
          screen.render(assigns)
        else
          ~MOB"""
          <Box fill_width={true} fill_height={true} align="center" background={:background}>
            <Text text={hint} font={:default} text_size={:lg} text_color={:muted} />
          </Box>
          """
        end

      ~MOB"""
      <Row id="list_detail" fill_width={true} fill_height={true} background={:border}>
        <Column weight={2} fill_height={true}>
          {list}
        </Column>
        <Spacer size={1} />
        <Column weight={3} fill_height={true}>
          {detail}
        </Column>
      </Row>
      """
    else
      list
    end
  end

  def select(socket, key, item) do
    socket
    |> Socket.assign(key, item)
    |> Socket.assign(embedded: true, confirm_delete: false, show_actions: false)
  end

  def clear(socket) do
    Socket.assign(socket,
      embedded: false,
      confirm_delete: false,
      show_actions: false,
      record: nil,
      memory: nil
    )
  end

  def refresh(%{assigns: %{embedded: true, record: record}} = socket, records) do
    case Enum.find(records, &(&1["id"] == record["id"])) do
      nil -> clear(socket)
      item -> Socket.assign(socket, :record, item)
    end
  end

  def refresh(socket, _), do: socket

  def header(assigns, title) do
    if assigns[:embedded], do: [], else: Bnana.RemoteUI.header(title)
  end
end
