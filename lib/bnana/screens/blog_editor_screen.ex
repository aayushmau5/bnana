defmodule Bnana.BlogEditorScreen do
  @moduledoc "Native Markdown editor with local draft persistence and read-only HTML preview."
  use Mob.Screen

  alias Bnana.Blogs

  @autosave_delay 450

  def mount(params, _session, socket) do
    Blogs.Sync.subscribe()
    draft = Blogs.get_draft!(params.draft_id)

    if Process.whereis(Mob.Device) do
      Mob.Device.subscribe(:app)
      Mob.Device.keep_awake(true)
    end

    {:ok,
     socket
     |> Mob.Socket.assign(:parent, params[:parent])
     |> Mob.Socket.assign(:draft, draft)
     |> Mob.Socket.assign(base: draft, online: false, sequence: 0)
     |> Mob.Socket.assign(:dirty, false)
     |> Mob.Socket.assign(:save_token, nil)
     |> Mob.Socket.assign(:save_timer, nil)
     |> Mob.Socket.assign(:save_state, "saved")}
  end

  def render(%{draft: draft} = assigns) do
    editor = %{
      draft_id: draft.id,
      draft_title: draft.title || "",
      markdown: draft.body || "",
      cursor: draft.cursor_position,
      editor_mode: draft.editor_mode,
      save_state: status(assigns),
      edit_sequence: assigns.sequence,
      preview_path: Bnana.App.priv_path("webviews/blog_editor/index.html")
    }

    ~MOB"""
    <Column background={:background} fill_width={true} fill_height={true}>
      {Mob.UI.native_view(Bnana.BlogEditor, id: :blog_editor, editor: editor)}
    </Column>
    """
  end

  defp status(%{save_state: state}) when state != "saved", do: state
  defp status(%{draft: %{conflict_copy: true}}), do: "Local conflict copy"
  defp status(%{draft: %{sync_enabled: false}}), do: "saved"
  defp status(%{online: false}), do: "Saved locally · Offline"
  defp status(%{draft: draft}), do: Blogs.status(draft)

  def handle_info({:blog_online, online}, socket),
    do: {:noreply, Mob.Socket.assign(socket, :online, online)}

  def handle_info({:blog_updated, id}, %{assigns: %{draft: %{id: id}, dirty: false}} = socket) do
    {:noreply, Mob.Socket.assign(socket, :draft, Blogs.get_draft!(id))}
  end

  # Advance the merge base only once UIKit has accepted the incoming text.
  def handle_info(
        {:blog_editor, "applied", %{"draft_id" => id, "title" => title, "body" => body}},
        socket
      )
      when id == socket.assigns.draft.id do
    {:noreply, Mob.Socket.assign(socket, :base, %{title: title, body: body})}
  end

  def handle_info({:tap, :back}, socket), do: {:noreply, close_editor(socket)}

  def handle_info({:blog_editor, event, %{"draft_id" => id} = message}, socket)
      when id == socket.assigns.draft.id and event in ["change", "view_state", "back"] do
    draft = socket.assigns.draft

    socket =
      Mob.Socket.assign(
        socket,
        :sequence,
        integer_value(message["sequence"], socket.assigns.sequence)
      )

    updated = %{
      draft
      | title: binary_value(message["title"], draft.title),
        body: binary_value(message["body"], draft.body),
        cursor_position: integer_value(message["cursor"], draft.cursor_position),
        editor_mode: editor_mode(message["mode"], draft.editor_mode)
    }

    socket =
      if updated == draft do
        socket
      else
        socket |> Mob.Socket.assign(:draft, updated) |> schedule_save()
      end

    {:noreply, if(event == "back", do: close_editor(socket), else: socket)}
  end

  def handle_info({:persist_draft, token}, %{assigns: %{save_token: token}} = socket) do
    {:noreply, persist_now(socket)}
  end

  def handle_info({:persist_draft, _stale_token}, socket), do: {:noreply, socket}

  def handle_info({:mob_device, :did_enter_background}, socket) do
    Mob.Device.keep_awake(false)
    {:noreply, persist_now(socket)}
  end

  def handle_info({:mob_device, :did_become_active}, socket) do
    Mob.Device.keep_awake(true)
    {:noreply, socket}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  # Bound latency during continuous typing on shared drafts.
  defp schedule_save(%{assigns: %{dirty: true, draft: %{sync_enabled: true}}} = socket),
    do: socket

  defp schedule_save(socket) do
    cancel_timer(socket.assigns.save_timer)
    token = make_ref()
    timer = Process.send_after(self(), {:persist_draft, token}, @autosave_delay)

    socket
    |> Mob.Socket.assign(:dirty, true)
    |> Mob.Socket.assign(:save_token, token)
    |> Mob.Socket.assign(:save_timer, timer)
    |> Mob.Socket.assign(:save_state, "saving")
  end

  defp persist_now(%{assigns: %{dirty: false}} = socket), do: socket

  defp persist_now(socket) do
    cancel_timer(socket.assigns.save_timer)
    draft = socket.assigns.draft

    case Blogs.save_editor(socket.assigns.base, draft) do
      {:ok, saved} ->
        socket
        |> Mob.Socket.assign(:draft, saved)
        |> Mob.Socket.assign(:base, draft)
        |> Mob.Socket.assign(:dirty, false)
        |> Mob.Socket.assign(:save_token, nil)
        |> Mob.Socket.assign(:save_timer, nil)
        |> Mob.Socket.assign(:save_state, "saved")

      {:error, _changeset} ->
        socket
        |> Mob.Socket.assign(:save_token, nil)
        |> Mob.Socket.assign(:save_timer, nil)
        |> Mob.Socket.assign(:save_state, "error")
    end
  end

  def handle_back(socket) do
    socket = persist_now(socket)

    if socket.assigns.dirty do
      {:stay, socket}
    else
      if parent = socket.assigns.parent, do: send(parent, :refresh_drafts)
      {:pop, socket}
    end
  end

  def terminate(_reason, _socket) do
    if Process.whereis(Mob.Device), do: Mob.Device.keep_awake(false)
    :ok
  end

  defp close_editor(socket) do
    case handle_back(socket) do
      {:pop, socket} -> Mob.Socket.pop_screen(socket)
      {:stay, socket} -> socket
    end
  end

  defp binary_value(value, _fallback) when is_binary(value), do: value
  defp binary_value(_value, fallback), do: fallback

  defp integer_value(value, _fallback) when is_integer(value) and value >= 0, do: value
  defp integer_value(_value, fallback), do: fallback

  defp editor_mode(value, _fallback) when value in ["edit", "preview"], do: value
  defp editor_mode(_value, fallback), do: fallback

  defp cancel_timer(nil), do: :ok
  defp cancel_timer(token), do: Process.cancel_timer(token)
end
