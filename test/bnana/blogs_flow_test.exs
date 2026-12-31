defmodule Bnana.BlogsFlowTest do
  use Mob.ScreenCase, async: false

  alias Bnana.{BlogEditorScreen, Blogs, BlogsScreen, Repo}

  setup_all do
    previous_data_dir = System.get_env("MOB_DATA_DIR")
    data_dir = Path.join(System.tmp_dir!(), "bnana_blogs_#{System.unique_integer([:positive])}")
    System.put_env("MOB_DATA_DIR", data_dir)

    start_supervised!(Repo)

    migrations = Application.app_dir(:bnana, "priv/repo/migrations")
    Ecto.Migrator.run(Repo, migrations, :up, all: true, log: false)

    on_exit(fn ->
      if previous_data_dir do
        System.put_env("MOB_DATA_DIR", previous_data_dir)
      else
        System.delete_env("MOB_DATA_DIR")
      end

      File.rm_rf(data_dir)
    end)

    {:ok, cache: data_dir}
  end

  setup do
    Repo.delete_all(Bnana.BlogDraft)
    :ok
  end

  test "creates, updates, and lists drafts by most recent edit" do
    assert {:ok, first} = Blogs.create_draft()
    assert {:ok, second} = Blogs.create_draft(%{title: "Second thought"})
    assert {:ok, first} = Blogs.update_draft(first, %{title: "First thought", body: "A fragment"})

    assert [most_recent | _] = Blogs.list_drafts()
    assert most_recent.id == first.id
    assert Blogs.get_draft!(second.id).title == "Second thought"
  end

  test "dashboard creates a draft and opens its editor" do
    view = mount_screen(BlogsScreen)
    assert_renderable(view)
    assert text(view) =~ "No drafts yet"

    view = render_info(view, {:tap, :create_draft})

    assert navigated_to(view) == BlogEditorScreen
    assert [_draft] = Blogs.list_drafts()
  end

  test "dashboard deletes empty and written drafts after confirmation" do
    {:ok, empty_draft} = Blogs.create_draft()
    {:ok, written_draft} = Blogs.create_draft(%{title: "Keep moving", body: "Until deleted."})

    view = mount_screen(BlogsScreen)

    view =
      view
      |> render_info({:tap, {:actions, empty_draft.id}})
      |> render_info({:tap, {:delete_draft, empty_draft.id}})

    assert assigns(view).pending_delete == empty_draft.id
    assert text(view) =~ "Delete this draft?"
    view = render_info(view, {:tap, {:confirm_delete, empty_draft.id}})

    assert_raise Ecto.NoResultsError, fn -> Blogs.get_draft!(empty_draft.id) end

    view
    |> render_info({:tap, {:actions, written_draft.id}})
    |> render_info({:tap, {:delete_draft, written_draft.id}})
    |> render_info({:tap, {:confirm_delete, written_draft.id}})

    assert Blogs.list_drafts() == []
  end

  test "the ellipsis opens a content-sized bottom sheet for the selected draft" do
    {:ok, draft} = Blogs.create_draft(%{title: "Keep moving", body: "A copy worth keeping."})
    {:ok, other} = Blogs.create_draft()

    view = mount_screen(BlogsScreen)

    assert find(view, :box, on_tap: {self(), {:actions, draft.id}})
    view = render_info(view, {:tap, {:actions, draft.id}})
    assert_renderable(view)
    assert alerts(view) == []
    assert find(view, :sheet, id: "actions", detents: [%{type: :content}])
    assert find(view, :button, text: "Save to bin", on_tap: {self(), {:save_to_bin, draft.id}})
    assert find(view, :button, text: "Share Markdown", on_tap: {self(), {:share_draft, draft.id}})
    assert find(view, :button, text: "Delete", on_tap: {self(), {:delete_draft, draft.id}})

    view = render_info(view, {:dismiss, :actions})
    refute find(view, :sheet)
    assert assigns(view).action_id == nil

    view =
      view
      |> render_info({:tap, {:actions, other.id}})
      |> render_info({:tap, {:delete_draft, draft.id}})

    assert assigns(view).pending_delete == nil
    assert find(view, :button, text: "Delete", on_tap: {self(), {:delete_draft, other.id}})
  end

  test "Markdown sharing includes title and original formatting", %{cache: cache} do
    {:ok, draft} = Blogs.create_draft(%{title: "Field notes", body: "A **bold** move"})
    assert {:ok, path} = Blogs.export_markdown(draft, cache)
    assert Path.extname(path) == ".md"
    assert File.read!(path) == "# Field notes\n\nA **bold** move"
  end

  test "system back flushes a pending edit and refreshes the existing draft list" do
    {:ok, draft} = Blogs.create_draft()
    {:ok, router} = Mob.Screen.start_link(BlogsScreen, %{})
    parent = Mob.Screen.get_screen_pid(router)
    params = %{draft_id: draft.id, parent: parent}
    :ok = GenServer.call(router, {:navigate, {:push, BlogEditorScreen, params}})

    send(
      router,
      {:blog_editor, "change", %{"draft_id" => draft.id, "title" => "Before the timer"}}
    )

    send(router, {:mob, :back})

    assert Mob.Screen.get_screen_pid(router) == parent
    assert [%{title: "Before the timer"}] = Mob.Screen.get_socket(router).assigns.drafts
    assert Blogs.get_draft!(draft.id).title == "Before the timer"
    GenServer.stop(router)
  end

  test "editor debounces a change and persists the resumed position" do
    {:ok, draft} = Blogs.create_draft()
    view = mount_screen(BlogEditorScreen, %{draft_id: draft.id})

    assert_renderable(view)
    refute find(view, :web_view)
    assert find(view, :native_view, module: Bnana.BlogEditor)
    if Mob.ComponentRegistry.table() == :undefined, do: start_supervised!(Mob.ComponentRegistry)
    {expanded, _} = Mob.Component.expand(tree(view), self(), :no_render)
    assert find(expanded, :native_view, module: "Bnana_BlogEditor", draft_id: draft.id, weight: 1)
    {:ok, pid} = Mob.ComponentRegistry.lookup(self(), :blog_editor, Bnana.BlogEditor)

    payload = %{
      draft_id: draft.id,
      title: "Fragments from the road",
      body: "Written between places.",
      cursor: 9,
      mode: "edit"
    }

    send(pid, {:component_event, "change", Jason.encode!(payload)})
    assert_receive {:blog_editor, "change", _} = event
    Mob.ComponentRegistry.reconcile(self(), MapSet.new())
    view = render_info(view, event)
    assert assigns(view).save_state == "saving"

    assert assigns(view).dirty
    old_token = assigns(view).save_token
    state = %{"draft_id" => draft.id, "mode" => "preview", "cursor" => 9}
    view = render_info(view, {:blog_editor, "view_state", state})
    view = render_info(view, {:persist_draft, old_token})
    assert assigns(view).dirty
    token = assigns(view).save_token
    view = render_info(view, {:persist_draft, token})

    refute assigns(view).dirty
    assert assigns(view).save_state == "saved"
    saved = Blogs.get_draft!(draft.id)
    assert saved.title == "Fragments from the road"
    assert saved.body == "Written between places."
    assert saved.cursor_position == 9
    assert saved.editor_mode == "preview"

    reopened = mount_screen(BlogEditorScreen, %{draft_id: draft.id})
    assert %{props: %{editor: editor}} = find(reopened, :native_view)
    assert editor.markdown == saved.body
    assert editor.editor_mode == "preview"
    assert editor.cursor == 9
  end

  test "native back flushes the final snapshot and ignores a different draft" do
    {:ok, draft} = Blogs.create_draft()
    view = mount_screen(BlogEditorScreen, %{draft_id: draft.id})
    snapshot = %{"draft_id" => draft.id, "body" => "🚆 train", "cursor" => 2}
    stale = %{snapshot | "draft_id" => draft.id + 1}
    view = render_info(view, {:blog_editor, "change", stale})
    refute assigns(view).dirty
    render_info(view, {:blog_editor, "back", snapshot})
    assert %{body: "🚆 train", cursor_position: 2} = Blogs.get_draft!(draft.id)
  end

  defmodule TestClient do
    def subscribe, do: :ok

    def request("blogs", action, data) do
      ref = make_ref()
      send(:blogs_test, {:request, ref, action, data})
      ref
    end
  end

  defp connected_sync do
    Process.register(self(), :blogs_test)
    sync = start_supervised!({Blogs.Sync, client: TestClient})
    Blogs.Sync.subscribe()
    send(sync, {:phoenix_status, %{status: :connected}})
    assert_receive {:blog_online, true}
    sync
  end

  defp remote(body) do
    %{remote_id: Ecto.UUID.generate(), revision: 1, title: "Shared", body: body}
  end

  test "only chosen drafts sync, including after offline changes and a restart" do
    {:ok, _} = Blogs.create_draft(%{body: "Private"})
    {:ok, draft} = Blogs.create_draft(%{body: "Initial"})
    view = mount_screen(BlogsScreen) |> render_info({:tap, {:actions, draft.id}})
    assert find(view, :button, text: "Sync with Phoenix")
    render_info(view, {:tap, {:sync, draft.id, true}})
    local = Blogs.get_draft!(draft.id)
    assert local.sync_enabled
    assert Blogs.pending?(local)
    {:ok, edited} = Blogs.save_editor(local, %{local | body: "Offline"})
    sync = connected_sync()
    assert_receive {:request, ref, "save", %{body: "Offline", revision: 0, id: id}}
    assert id == local.remote_id
    refute_receive {:request, _, _, _}, 20

    # An older acknowledgement must not discard the next sentence.
    {:ok, _} = Blogs.save_editor(edited, %{edited | body: "Offline and more"})
    data = %{"id" => id, "revision" => 1, "title" => "", "body" => "Offline"}

    send(
      sync,
      {:phoenix_reply, ref, "blogs", "save", {:ok, %{"status" => "ok", "draft" => data}}}
    )

    assert_receive {:request, ref2, "save", %{body: "Offline and more", revision: 1}}
    {:ok, _} = Blogs.set_sync(draft.id, false)

    send(
      sync,
      {:phoenix_reply, ref2, "blogs", "save",
       {:ok, %{"status" => "ok", "draft" => %{data | "revision" => 2}}}}
    )

    send(sync, {:phoenix_event, "blog-changed", %{"id" => id, "revision" => 3}})
    refute_receive {:request, _, _, _}, 30
    assert %{body: "Offline and more", sync_enabled: false} = Blogs.get_draft!(draft.id)
  end

  test "incoming updates refresh the open editor and preserve local mode without echo" do
    snapshot = remote("Initial")
    {:ok, draft} = Blogs.import_remote(snapshot)
    {:ok, _} = Blogs.update_draft(draft, %{editor_mode: "preview", cursor_position: 3})
    sync = connected_sync()
    view = mount_screen(BlogEditorScreen, %{draft_id: draft.id})
    assert_receive {:request, ref, "get", _}
    data = %{"id" => snapshot.remote_id, "revision" => 2, "title" => "Web", "body" => "Incoming"}
    send(sync, {:phoenix_event, "blog-changed", %{"id" => snapshot.remote_id, "revision" => 3}})
    send(sync, {:phoenix_reply, ref, "blogs", "get", {:ok, data}})
    assert_receive {:blog_updated, _} = event
    view = render_info(view, event)
    assert %{body: "Incoming", editor_mode: "preview", cursor_position: 3} = assigns(view).draft
    assert_receive {:request, ref2, "get", _}
    send(sync, {:phoenix_reply, ref2, "blogs", "get", {:ok, %{data | "revision" => 3}}})
    assert_receive {:blog_updated, _}
    refute_receive {:request, _, _, _}, 20
  end

  test "non-overlapping offline edits merge on reconnect and queue a revision-checked save" do
    snapshot = remote("🚆 train station")
    {:ok, draft} = Blogs.import_remote(snapshot)
    {:ok, _} = Blogs.save_editor(draft, %{draft | body: "🚗 train station"})
    sync = connected_sync()
    assert_receive {:request, ref, "save", %{revision: 1}}

    data = %{
      "id" => snapshot.remote_id,
      "revision" => 2,
      "title" => "Web",
      "body" => "🚆 train station!"
    }

    send(
      sync,
      {:phoenix_reply, ref, "blogs", "save", {:ok, %{"status" => "conflict", "draft" => data}}}
    )

    assert_receive {:request, _, "save", %{body: "🚗 train station!", title: "Web", revision: 2}}
    assert [%{base_body: "🚆 train station!"}] = Blogs.list_drafts()
  end

  test "overlapping edits keep the open local copy and a separate linked remote" do
    snapshot = remote("Original")
    {:ok, draft} = Blogs.import_remote(snapshot)
    {:ok, _} = Blogs.save_editor(draft, %{draft | body: "Phone"})
    {:ok, copy} = Blogs.reconcile(%{snapshot | body: "Server", revision: 2}, nil)
    assert copy.id == draft.id
    assert copy.conflict_copy and not copy.sync_enabled
    assert copy.body == "Phone"
    assert [%{body: "Server", revision: 2}] = Blogs.linked()
    assert length(Blogs.list_drafts()) == 2
    assert {:ok, nil} = Blogs.reconcile(snapshot, nil)
  end

  test "remote edits crossing the editor autosave preserve both changes" do
    snapshot = remote("paragraph")
    {:ok, draft} = Blogs.import_remote(snapshot)
    view = mount_screen(BlogEditorScreen, %{draft_id: draft.id})

    view =
      render_info(
        view,
        {:blog_editor, "change", %{"draft_id" => draft.id, "body" => "paragraph!"}}
      )

    {:ok, _} = Blogs.reconcile(%{snapshot | revision: 2, body: "New paragraph"}, nil)
    view = render_info(view, {:blog_updated, draft.id})
    render_info(view, {:persist_draft, assigns(view).save_token})
    assert Blogs.get_draft!(draft.id).body == "New paragraph!"
  end

  test "a failed sync resumes from SQLite, and old replies cannot undo a newer edit" do
    {:ok, local} = Blogs.create_draft(%{title: "Persistent", body: "Some text"})
    {:ok, draft} = Blogs.set_sync(local.id, true)
    sync = connected_sync()
    assert_receive {:request, ref, "save", %{revision: 0}}
    send(sync, {:phoenix_status, %{status: :suspended}})
    assert_receive {:blog_online, false}
    {:ok, _} = Blogs.save_editor(draft, %{draft | body: "   "})
    send(sync, {:phoenix_status, %{status: :connected}})
    assert_receive {:request, _, "save", %{revision: 0, body: "   "}}

    data = %{
      "id" => draft.remote_id,
      "revision" => 1,
      "title" => local.title,
      "body" => local.body
    }

    send(
      sync,
      {:phoenix_reply, ref, "blogs", "save", {:ok, %{"status" => "ok", "draft" => data}}}
    )

    :sys.get_state(sync)
    assert %{revision: 0, body: "   "} = Blogs.get_draft!(draft.id)
    stop_supervised!(Blogs.Sync)
    start_supervised!({Blogs.Sync, client: TestClient})
    send(Blogs.Sync, {:phoenix_status, %{status: :connected}})
    assert_receive {:request, _, "save", %{revision: 0, body: "   "}}
  end

  test "import creates a single linked draft, and stopping and resuming keeps its identity" do
    snapshot = remote("> (card) **Hello**")
    {:ok, draft} = Blogs.import_remote(snapshot)
    assert {:error, _} = Blogs.import_remote(snapshot)
    {:ok, paused} = Blogs.set_sync(draft.id, false)
    assert {:ok, nil} = Blogs.reconcile(%{snapshot | body: "new", revision: 2}, nil)
    assert paused.body == Blogs.get_draft!(paused.id).body
    {:ok, resumed} = Blogs.set_sync(paused.id, true)
    assert resumed.remote_id == snapshot.remote_id
    assert [^resumed] = Blogs.list_drafts()
  end
end
