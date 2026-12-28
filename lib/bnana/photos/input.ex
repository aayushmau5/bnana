defmodule Bnana.Photos.Input do
  @moduledoc "Native multi-image picker, Files, paste and drop into a private staging directory."
  use Mob.Component

  def mount(props, socket),
    do: {:ok, Mob.Socket.assign(socket, Map.take(props, [:directory, :disabled]))}

  def render(assigns), do: Map.take(assigns, [:directory, :disabled])

  def handle_event(event, payload, socket) do
    send(socket.__mob__.screen_pid, {:photo_input, event, payload})
    {:noreply, socket}
  end
end
