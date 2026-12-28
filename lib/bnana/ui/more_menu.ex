defmodule Bnana.MoreMenu do
  @moduledoc "A native ellipsis menu that sends the selected action to its Mob screen."
  use Mob.Component

  def mount(props, socket) do
    {:ok, Mob.Socket.assign(socket, label: props.label, items: props.items)}
  end

  def render(assigns) do
    items = Enum.map(assigns.items, &Map.update!(&1, :action, fn tag -> Atom.to_string(tag) end))
    %{menu_label: assigns.label, menu_items: items}
  end

  def handle_event("select", %{"action" => name}, socket) do
    if item = Enum.find(socket.assigns.items, &(Atom.to_string(&1.action) == name)) do
      send(socket.__mob__.screen_pid, {:tap, item.action})
    end

    {:noreply, socket}
  end
end
