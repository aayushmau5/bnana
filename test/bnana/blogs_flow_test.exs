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
end
