defmodule Bnana.Blogs.Sync do
  @moduledoc """
  Syncs opted-in drafts even when the editor is closed. SQLite holds both
  pending work and the last shared revision. Only one request per draft can
  be in flight, and its acknowledgement only covers the text it actually sent.
  """
  use GenServer

  alias Bnana.{Blogs, PhoenixClient}

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  def subscribe, do: GenServer.cast(__MODULE__, {:subscribe, self()})

  def changed(draft, reason \\ :local),
    do: GenServer.cast(__MODULE__, {:changed, draft.id, draft.remote_id, reason})

  @impl true
  def init(opts) do
    client = Keyword.get(opts, :client, PhoenixClient)
    client.subscribe()
    {:ok, %{client: client, online: false, requests: %{}, listeners: MapSet.new()}}
  end

  @impl true
  def handle_cast({:subscribe, pid}, state) do
    Process.monitor(pid)
    send(pid, {:blog_online, state.online})
    {:noreply, %{state | listeners: MapSet.put(state.listeners, pid)}}
  end

  def handle_cast({:changed, id, remote_id, reason}, state) do
    broadcast(state, {:blog_updated, id})
    {:noreply, sync(state, remote_id, reason)}
  end

  @impl true
  def handle_info({:DOWN, _, :process, pid, _}, state) do
    {:noreply, %{state | listeners: MapSet.delete(state.listeners, pid)}}
  end

  def handle_info({:phoenix_status, %{status: status}}, state) do
    online = status == :connected
    broadcast(state, {:blog_online, online})
    state = %{state | online: online}

    if online do
      {:noreply, Enum.reduce(Blogs.linked(), state, &sync(&2, &1.remote_id, :refresh))}
    else
      {:noreply, %{state | requests: %{}}}
    end
  end

  def handle_info({:phoenix_event, "blog-changed", %{"id" => id, "revision" => rev}}, state)
      when is_binary(id) and is_integer(rev) do
    {:noreply, sync(state, id, rev)}
  end

  def handle_info({:phoenix_reply, ref, "blogs", _, reply}, state) do
    case Enum.find(state.requests, fn {_, request} -> request.ref == ref end) do
      nil -> {:noreply, state}
      {id, request} -> {:noreply, finish(state, id, request, reply)}
    end
  end

  # Also recover if the socket request task exits without sending its reply.
  def handle_info({:expired, id, ref}, state) do
    case state.requests[id] do
      %{ref: ^ref} = request -> {:noreply, finish(state, id, request, :timeout)}
      _ -> {:noreply, state}
    end
  end

  def handle_info({:retry, id}, state), do: {:noreply, sync(state, id, :refresh)}
  def handle_info(_, state), do: {:noreply, state}

  defp sync(%{online: false} = state, _, _), do: state
  defp sync(state, nil, _), do: state

  defp sync(state, id, reason) do
    case {Blogs.by_remote(id), state.requests[id]} do
      {%{sync_enabled: true} = draft, nil} ->
        cond do
          Blogs.pending?(draft) ->
            data = %{id: id, revision: draft.revision, title: draft.title, body: draft.body}
            request(state, id, "save", data)

          reason == :refresh or (is_integer(reason) and reason > draft.revision) ->
            request(state, id, "get", %{id: id})

          true ->
            state
        end

      {%{sync_enabled: true}, request} when is_integer(reason) ->
        put_in(state.requests[id].wanted, max(request.wanted, reason))

      _ ->
        state
    end
  end

  defp request(state, id, action, payload) do
    ref = state.client.request("blogs", action, payload)
    timer = Process.send_after(self(), {:expired, id, ref}, 16_000)

    put_in(state.requests[id], %{ref: ref, timer: timer, action: action, sent: payload, wanted: 0})
  end

  defp finish(state, id, request, reply) do
    Process.cancel_timer(request.timer)
    state = %{state | requests: Map.delete(state.requests, id)}

    with {data, ack} <- response(request, reply),
         %{remote_id: ^id} = remote <- Blogs.snapshot(data),
         {:ok, saved} <- Blogs.reconcile(remote, ack) do
      if saved, do: broadcast(state, {:blog_updated, saved.id})
      sync(state, id, request.wanted)
    else
      _ ->
        Process.send_after(self(), {:retry, id}, 5_000)
        state
    end
  end

  defp response(%{action: "save", sent: sent}, {:ok, %{"status" => "ok", "draft" => draft}}),
    do: {draft, sent}

  defp response(%{action: "save"}, {:ok, %{"status" => "conflict", "draft" => draft}}),
    do: {draft, nil}

  defp response(%{action: "get"}, {:ok, draft}), do: {draft, nil}
  defp response(_, _), do: :error

  defp broadcast(state, message), do: Enum.each(state.listeners, &send(&1, message))
end
