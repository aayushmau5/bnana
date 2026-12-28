defmodule Bnana.MobFeaturesTest do
  use Mob.ScreenCase, async: true

  alias Bnana.{
    AnalyticsScreen,
    BinScreen,
    CommentsScreen,
    ContactMessagesScreen,
    MemoryBookEditorScreen,
    RemoteEditorScreen
  }

  test "Back protects remote edits but lets unchanged records close" do
    for kind <- [:edit_note, :edit_bin, :edit_comment, :reply_comment, :new_bin, :new_note] do
      original =
        mount_screen(RemoteEditorScreen, %{
          kind: kind,
          record: %{"content" => "Old", "text" => "Old"}
        })

      assert navigated_to(render_back(original)) == {:pop}

      changed =
        render_info(original, {:webview, :message, %{"event" => "change", "body" => "Updated"}})

      warned = render_back(changed)
      assert [_] = alerts(warned)
      kept = answer_alert(warned, "Keep editing")
      assert assigns(kept).body == "Updated"
      refute navigated_to(kept)
      warned = render_info(kept, {:webview, :message, %{"event" => "back"}})
      assert navigated_to(answer_alert(warned, "Discard")) == {:pop}
    end
  end

  test "memory back button and swipe protect unsaved text" do
    view = mount_screen(MemoryBookEditorScreen)
    assert navigated_to(render_back(view)) == {:pop}

    changed =
      render_info(view, {:webview, :message, %{"event" => "change", "body" => "Remember"}})

    kept = changed |> render_back() |> answer_alert("Keep editing")
    assert assigns(kept).body == "Remember"

    assert kept |> render_info({:tap, :back}) |> answer_alert("Discard") |> navigated_to() ==
             {:pop}
  end

  test "drag selects and clamps the day, tap opens details, dismissal keeps selection" do
    daily = [%{"date" => "2026-01-01", "views" => 7}, %{"date" => "2026-01-02", "views" => 11}]

    socket =
      simulate(AnalyticsScreen, %{
        daily: daily,
        stats: %{},
        devices: [],
        blogs_expanded: false,
        error: nil
      })

    {:noreply, socket} = AnalyticsScreen.handle_info({:drag, :visits, %{x: -5}}, socket)
    assert socket.assigns.day_index == 0
    {:noreply, socket} = AnalyticsScreen.handle_info({:drag, :visits, %{x: 300}}, socket)
    tree = AnalyticsScreen.render(socket.assigns)
    assert text(tree) =~ "2026-01-02 · 11 visits"
    refute find(tree, :sheet)
    {:noreply, socket} = AnalyticsScreen.handle_info({:tap, :visits}, socket)
    tree = AnalyticsScreen.render(socket.assigns)
    assert_renderable(tree)
    assert find(tree, :sheet)
    assert text(tree) =~ "+4 vs previous day"
    {:noreply, socket} = AnalyticsScreen.handle_info({:dismiss, :day}, socket)
    assert socket.assigns.day_index == 1
    refute find(AnalyticsScreen.render(socket.assigns), :sheet)
  end

  test "wide Bin and Contact open beside the list, compact windows push a screen" do
    for {screen, key, tag, detail, label} <- [
          {BinScreen, :pastes, :open_bin, Bnana.BinDetailScreen, "Paste actions"},
          {ContactMessagesScreen, :messages, :open_message, Bnana.ContactMessageScreen,
           "Reply by email"}
        ] do
      assignments = %{key => [%{"id" => 4, "message" => "Hi", "content" => "Hi"}], error: nil}
      socket = simulate(screen, assignments)
      {:noreply, compact} = screen.handle_info({:tap, {tag, 4}}, socket)
      assert {:push, ^detail, _} = compact.__mob__.nav_action
      wide = Mob.Socket.assign(socket, :size_class, {:regular, :regular})
      {:noreply, wide} = screen.handle_info({:tap, {tag, 4}}, wide)
      tree = screen.render(wide.assigns)
      assert_renderable(tree)
      assert find(tree, :row, id: "list_detail")
      assert find(tree, :button, text: label)

      if key == :pastes do
        {:noreply, wide} = screen.handle_info({:tap, :paste_actions}, wide)
        assert find(screen.render(wide.assigns), :sheet)
        {:noreply, wide} = screen.handle_info({:tap, :delete}, wide)
        assert text(screen.render(wide.assigns)) =~ "Delete this paste?"
      end
    end
  end

  test "comment actions and blog picker wrap" do
    socket =
      simulate(CommentsScreen, %{
        blogs: ["first", "second"],
        selected_blog: "first",
        blog_picker_expanded: true,
        comments: [%{"id" => 1, "content" => "Hi"}],
        error: nil
      })

    {:noreply, socket} = CommentsScreen.handle_info({:tap, {:actions, 1}}, socket)
    tree = CommentsScreen.render(socket.assigns)
    assert_renderable(tree)
    assert find(tree, :sheet)
    assert length(find_all(tree, :wrap)) == 2
    assert find(tree, :button, text: "Reply")
  end

  # Exercise the view and events without opening a Phoenix connection.
  defp simulate(module, assigns), do: module |> Mob.Socket.new() |> Mob.Socket.assign(assigns)
end
