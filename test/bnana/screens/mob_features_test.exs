defmodule Bnana.MobFeaturesTest do
  use Mob.ScreenCase, async: true

  alias Bnana.{
    AnalyticsScreen,
    BinDetailScreen,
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

  test "changing the visit period updates the bars, average and detail dates together" do
    daily = for i <- 1..10, do: %{"date" => Date.to_iso8601(Date.new!(2026, 1, i)), "views" => i}

    socket =
      simulate(AnalyticsScreen, %{
        daily: daily,
        stats: %{},
        devices: [],
        blogs_expanded: false,
        error: nil
      })

    {:noreply, socket} = AnalyticsScreen.handle_info({:tap, {:period, 7}}, socket)
    tree = AnalyticsScreen.render(socket.assigns)
    assert text(tree) =~ "49 visits in 7 days"
    assert find(tree, :text, text: "7")
    assert Enum.count(find(tree, :canvas).props.draw, &(&1.op == :rect)) == 7

    {:noreply, socket} = AnalyticsScreen.handle_info({:drag, :visits, %{x: 12}}, socket)
    {:noreply, socket} = AnalyticsScreen.handle_info({:tap, :visits}, socket)
    assert text(AnalyticsScreen.render(socket.assigns)) =~ "2026-01-04 · 4 visits"

    {:noreply, socket} = AnalyticsScreen.handle_info({:tap, {:period, 30}}, socket)
    tree = AnalyticsScreen.render(socket.assigns)
    refute find(tree, :sheet)
    assert socket.assigns.day_index == nil
    assert text(tree) =~ "55 visits in 10 days"
    assert Enum.count(find(tree, :canvas).props.draw, &(&1.op == :rect)) == 10
  end

  test "empty days have no phantom bars and a zero count can still be selected" do
    data = %{
      daily: [%{"date" => "2026-01-01", "views" => 0}],
      stats: %{},
      devices: [],
      blogs_expanded: false,
      error: nil
    }

    socket = simulate(AnalyticsScreen, data)
    {:noreply, socket} = AnalyticsScreen.handle_info({:tap, :visits}, socket)
    tree = AnalyticsScreen.render(socket.assigns)
    assert text(tree) =~ "2026-01-01 · 0 visits"
    refute Enum.any?(find(tree, :canvas).props.draw, &(&1.op == :rect))
    refute find(AnalyticsScreen.render(%{data | daily: []}), :canvas)
  end

  test "editing a counter keeps the original list mounted under the sheet" do
    socket = simulate(Bnana.LastTimeScreen, %{items: [], error: nil, editor: nil})
    {:noreply, socket} = Bnana.LastTimeScreen.handle_info({:tap, :new}, socket)
    tree = assert_renderable(Bnana.LastTimeScreen.render(socket.assigns))
    assert find(tree, :sheet, id: "counter")
    assert find(tree, :scroll, id: "last_time_scroll")
    assert find(tree, :text_field, id: "last_time_name")
    {:noreply, socket} = Bnana.LastTimeScreen.handle_info({:dismiss, :counter}, socket)
    refute find(Bnana.LastTimeScreen.render(socket.assigns), :sheet)
  end

  test "Bin shares directly and keeps Copy, Edit and Delete in a bottom sheet" do
    record = %{"id" => 4, "content" => "Plain text\nSecond line"}
    view = mount_screen(BinDetailScreen, %{record: record})
    assert find(view, :button, text: "Share", on_tap: {self(), :share})
    refute find(view, :sheet)

    opened = render_info(view, {:tap, :paste_actions})
    assert_renderable(opened)
    assert alerts(opened) == []
    sheet = find(opened, :sheet, id: "actions", detents: [%{type: :content}])
    refute find(sheet, :button, text: "Share")
    assert find(sheet, :button, text: "Copy", on_tap: {self(), :copy})
    assert find(sheet, :button, text: "Edit", on_tap: {self(), :edit})
    assert find(sheet, :button, text: "Delete", on_tap: {self(), :delete})

    refute find(render_info(opened, {:dismiss, :actions}), :sheet)
    editing = render_info(opened, {:tap, :edit})
    assert navigated_to(editing) == RemoteEditorScreen
    assert assigns(editing).paste_sheet == nil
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
        assert find(tree, :button, text: "Share", on_tap: {self(), :share})
        {:noreply, wide} = screen.handle_info({:tap, :paste_actions}, wide)
        assert find(screen.render(wide.assigns), :sheet, id: "actions")
        {:noreply, wide} = screen.handle_info({:tap, :delete}, wide)
        assert text(screen.render(wide.assigns)) =~ "Delete this paste?"
        {:noreply, wide} = screen.handle_info({:tap, :cancel_delete}, wide)
        refute find(screen.render(wide.assigns), :sheet)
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
