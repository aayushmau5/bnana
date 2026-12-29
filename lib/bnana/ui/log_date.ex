defmodule Bnana.LogDate do
  @moduledoc "Native calendar and explicit log action for one Last Time counter."
  use Mob.Component

  def mount(props, socket), do: {:ok, Mob.Socket.assign(socket, :counter_id, props.counter_id)}
  def render(assigns), do: %{counter_id: assigns.counter_id}

  def handle_event("log", %{"counter_id" => id, "date" => day}, socket)
      when id == socket.assigns.counter_id and is_binary(day) do
    send(socket.__mob__.screen_pid, {:log_date, id, day})
    {:noreply, socket}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}
end
