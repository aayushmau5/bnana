defmodule Bnana.BlogEditor do
  @moduledoc "Connects the native Markdown editor to the draft owned by its screen."
  use Mob.Component

  def mount(props, socket) do
    {:ok, Mob.Socket.assign(socket, :editor, props.editor)}
  end

  def render(assigns), do: Map.put(assigns.editor, :weight, 1)

  def handle_event(event, %{"draft_id" => id} = payload, socket)
      when event in ["change", "view_state", "back", "applied"] and
             id == socket.assigns.editor.draft_id do
    send(socket.__mob__.screen_pid, {:blog_editor, event, payload})
    {:noreply, socket}
  end

  def handle_event(_, _, socket), do: {:noreply, socket}
end
