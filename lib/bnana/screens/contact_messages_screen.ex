defmodule Bnana.ContactMessagesScreen do
  @moduledoc "Read-only native contact inbox."

  use Mob.Screen

  alias Bnana.{PhoenixClient, RemoteUI}

  @display_font :default

  def mount(_params, _session, socket) do
    PhoenixClient.subscribe()
    load_messages()
    {:ok, socket |> Mob.Socket.assign(:messages, nil) |> Mob.Socket.assign(:error, nil)}
  end

  def render(assigns) do
    Bnana.Panes.render(assigns, list(assigns), Bnana.ContactMessageScreen, "Select a message")
  end

  defp list(assigns) do
    content = message_content(assigns)

    ~MOB"""
    <Column background={:background} fill_width={true} fill_height={true}>
      {RemoteUI.header("Contact")}
      <Box background={:background} fill_width={true} fill_height={true} align="top">
        <Scroll id="contact_scroll" background={:background}>
          <Column padding={20} fill_width={true}>
            {content}
            <Spacer size={:space_xl} />
          </Column>
        </Scroll>
      </Box>
    </Column>
    """
  end

  def handle_info({:tap, :back}, socket), do: {:noreply, Mob.Socket.pop_screen(socket)}

  def handle_info({:tap, {:open_message, id}}, socket) do
    case Enum.find(socket.assigns.messages || [], &(&1["id"] == id)) do
      nil ->
        {:noreply, socket}

      message ->
        if Bnana.Panes.wide?(socket.assigns) do
          {:noreply, Bnana.Panes.select(socket, :record, message)}
        else
          {:noreply,
           Mob.Socket.push_screen(socket, Bnana.ContactMessageScreen, %{record: message})}
        end
    end
  end

  def handle_info({:phoenix_reply, _ref, "contact-messages", "get-all", {:ok, messages}}, socket) do
    {:noreply,
     socket
     |> Bnana.Panes.refresh(messages)
     |> Mob.Socket.assign(:messages, messages)
     |> Mob.Socket.assign(:error, nil)}
  end

  def handle_info({:phoenix_reply, _ref, "contact-messages", "get-all", {:error, reason}}, socket) do
    {:noreply, Mob.Socket.assign(socket, :error, "Could not load messages: #{inspect(reason)}")}
  end

  def handle_info({:phoenix_status, %{status: :connected}}, socket) do
    load_messages()
    {:noreply, socket}
  end

  def handle_info(message, %{assigns: %{embedded: true}} = socket) do
    Bnana.ContactMessageScreen.handle_info(message, socket)
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  def terminate(_reason, _socket) do
    PhoenixClient.unsubscribe()
    :ok
  end

  defp load_messages, do: PhoenixClient.request("contact-messages", "get-all")

  defp message_content(%{messages: nil, error: nil}), do: RemoteUI.loading("Opening messages…")
  defp message_content(%{error: error}) when is_binary(error), do: RemoteUI.error(error)

  defp message_content(%{messages: []}) do
    font = @display_font
    ~MOB(<Text
  text="No messages yet."
  text_size={:lg}
  font={font}
  text_color={:muted}
  text_align="center"
/>)
  end

  defp message_content(%{messages: messages}) do
    messages
    |> Enum.map(fn message ->
      excerpt = String.slice(message["message"] || "", 0, 120)
      timestamp = RemoteUI.short_time(message["inserted_at"])

      RemoteUI.row(message["email"] || "Unknown sender", {:open_message, message["id"]},
        subtitle: String.trim("#{timestamp}\n#{excerpt}")
      )
    end)
    |> RemoteUI.group()
  end
end
