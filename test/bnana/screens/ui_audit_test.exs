defmodule Bnana.UIAuditTest do
  use Mob.ScreenCase, async: false

  # Run Mob's real token resolution, event registration and JSON encoder in BEAM.
  defmodule TestBridge do
    def clear_taps, do: :ok
    def set_transition(_animation), do: :ok
    def register_tap(_handler), do: System.unique_integer([:positive])
    def set_root(json), do: send(self(), {:tree, json})
  end

  setup do
    previous = Mob.Theme.current()
    Mob.Theme.set(Bnana.Theme)
    on_exit(fn -> Mob.Theme.set(previous) end)
  end

  test "the renderer resolves bundled faces and sheet events for iOS" do
    sheet =
      Bnana.Actions.sheet("New memory", [Bnana.Actions.button("Take a photo", :capture_photo)])

    assert {:ok, :json_tree} = Mob.Renderer.render(sheet, :ios, TestBridge)
    assert_received {:tree, json}
    assert json =~ "sans-serif"

    for {tree, face} <- [
          {Bnana.BinDetailScreen.render(%{record: %{"content" => "code"}, paste_sheet: nil}),
           "FiraCode-Regular"},
          {Bnana.ContactMessageScreen.render(%{record: %{"message" => "hello"}}), "IBMPlexSans"}
        ] do
      assert {:ok, :json_tree} = Mob.Renderer.render(tree, :ios, TestBridge)
      assert_received {:tree, native}
      assert native =~ face
    end

    assert json =~ "on_dismiss"
    assert json =~ "on_tap"
  end

  test "all screens render native-supported trees with empty or missing content" do
    screens = [
      {Bnana.HomeScreen, %{}},
      {Bnana.BlogsScreen, %{drafts: [], pending_delete: nil, remote: nil}},
      {Bnana.BlogEditorScreen, %{draft: %Bnana.BlogDraft{}, save_state: "saved", sequence: 0}},
      {Bnana.RemoteEditorScreen, %{}},
      {Bnana.MemoryBookScreen, %{memories: []}},
      {Bnana.MemoryScreen, %{memory: nil, confirm_delete: false}},
      {Bnana.MemoryBookEditorScreen,
       %{keyboard_open: false, photo_source: nil, photo_action: nil, saving: false}},
      {Bnana.SavedLinksScreen, %{links: [], revealed_link_id: nil, pending_delete: nil}},
      {Bnana.LinkCaptureScreen,
       %{title: "A link", url: "https://example.com", title_status: :idle}},
      {Bnana.IncentivesScreen, %{title: "Missing link", url: "", status: {:error, :not_found}}},
      {Bnana.PhoenixScreen,
       %{connection: %{status: :needs_secret, configured?: false}, secret: ""}},
      {Bnana.AnalyticsScreen,
       %{stats: %{}, daily: [], devices: [], blogs_expanded: true, error: nil}},
      {Bnana.AnalyticsScreen,
       %{
         stats: %{},
         daily: [%{"date" => "2026-01-01", "views" => 30}],
         devices: [%{"count" => 3}],
         blogs_expanded: false,
         error: nil
       }},
      {Bnana.BinScreen, %{pastes: [], error: nil}},
      {Bnana.BinDetailScreen, %{record: %{}, paste_sheet: nil}},
      {Bnana.WorkspacesScreen, %{workspaces: [], error: nil}},
      {Bnana.NotesScreen, %{workspace: %{}, notes: [], pending_delete: nil, error: nil}},
      {Bnana.NotesScreen,
       %{workspace: %{}, notes: [%{"id" => 1, "text" => "One"}], pending_delete: 1, error: nil}},
      {Bnana.CommentsScreen,
       %{blogs: [], selected_blog: nil, blog_picker_expanded: false, comments: [], error: nil}},
      {Bnana.ContactMessagesScreen, %{messages: [], error: nil}},
      {Bnana.ContactMessageScreen, %{record: %{}}}
    ]

    for {screen, assigns} <- screens do
      tree = assert_renderable(screen.render(assigns))
      assert {:ok, :json_tree} = Mob.Renderer.render(tree, :ios, TestBridge)
    end
  end

  test "a missing link has no retry or credential replacement actions" do
    tree =
      Bnana.IncentivesScreen.render(%{title: "Missing", url: "", status: {:error, :not_found}})

    assert text(tree) =~ "no longer exists"
    refute find(tree, :button, text: "Try again")
    refute find(tree, :button, text: "Replace token")
  end

  test "credential fields preserve typed input across renders" do
    tree =
      Bnana.IncentivesScreen.render(%{
        title: "Link",
        url: "",
        status: :needs_token,
        token: "typed"
      })

    assert find(tree, :text_field, value: "typed")

    tree =
      Bnana.PhoenixScreen.render(%{
        connection: %{status: :needs_secret, configured?: false},
        secret: "typed"
      })

    assert find(tree, :text_field, value: "typed")
  end
end
