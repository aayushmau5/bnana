defmodule Bnana.LastTimeScreenTest do
  use Mob.ScreenCase, async: false

  alias Bnana.{LastTime, LastTimeRepo, LastTimeScreen}

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    previous = System.get_env("BNANA_WIDGET_DIR")
    System.put_env("BNANA_WIDGET_DIR", dir)

    on_exit(fn ->
      if previous,
        do: System.put_env("BNANA_WIDGET_DIR", previous),
        else: System.delete_env("BNANA_WIDGET_DIR")

      File.rm_rf!(dir)
    end)

    start_supervised!(LastTimeRepo)
    migrations = Application.app_dir(:bnana, "priv/last_time_migrations")
    Ecto.Migrator.run(LastTimeRepo, migrations, :up, all: true, log: false)
    {:ok, _} = LastTime.save(nil, "Water plants", "7")
    [%{"id" => id}] = LastTime.list()
    %{id: id}
  end

  test "new and existing counters use a full-height editor with separate header controls", %{
    id: id
  } do
    view = mount_screen(LastTimeScreen)

    for action <- [:new, {:edit, id}] do
      opened = render_info(view, {:tap, action})
      assert_renderable(opened)
      sheet = find(opened, :sheet, id: "counter", detents: [:large], background: :background)
      assert find(sheet, :text_field, id: "last_time_rhythm", keyboard: "number")
      assert find(sheet, :button, text: "Save", on_tap: {self(), :save})
      assert find(sheet, :button, text: "Cancel", on_tap: {self(), :back})
      assert !!find(sheet, :button, text: "Delete counter") == (action != :new)
      refute find(render_info(opened, {:tap, :back}), :sheet)
    end

    saved =
      view
      |> render_info({:tap, {:edit, id}})
      |> render_info({:change, :rhythm, "3"})
      |> render_info({:tap, :save})

    refute find(saved, :sheet)
    assert [%{"interval_days" => 3}] = LastTime.list()
  end

  test "the native date control logs only the selected counter and a valid local day", %{id: id} do
    view = mount_screen(LastTimeScreen) |> render_info({:tap, {:details, id}})
    refute find(view, :text_field, id: "last_time_date")
    assert find(view, :native_view, module: Bnana.LogDate, counter_id: id)

    if Mob.ComponentRegistry.table() == :undefined, do: start_supervised!(Mob.ComponentRegistry)
    {expanded, _} = Mob.Component.expand(tree(view), self(), :no_render)
    assert find(expanded, :native_view, module: "Bnana_LogDate", counter_id: id)
    {:ok, pid} = Mob.ComponentRegistry.lookup(self(), :last_time_date, Bnana.LogDate)
    send(pid, {:component_event, "log", Jason.encode!(%{counter_id: id, date: "2024-02-29"})})
    assert_receive {:log_date, ^id, "2024-02-29"} = event
    Mob.ComponentRegistry.reconcile(self(), MapSet.new())

    closed = render_info(view, {:tap, {:details, id}})
    render_info(closed, event)
    assert LastTime.history(id) == []

    future = Date.to_iso8601(Date.add(LastTime.today(), 1))
    invalid = render_info(view, {:log_date, id, future})
    assert assigns(invalid).error
    assert LastTime.history(id) == []

    logged = render_info(view, event)
    assert [%{"occurred_on" => "2024-02-29"}] = LastTime.history(id)
    assert text(render_info(logged, {:tap, {:toggle_history, id}})) =~ "Feb 29, 2024"
  end

  test "deleting a counter requires confirmation in the editor", %{id: id} do
    view = mount_screen(LastTimeScreen) |> render_info({:tap, {:edit, id}})
    kept = view |> render_info({:tap, :delete}) |> answer_alert("Cancel")
    assert find(kept, :sheet)
    assert [_] = LastTime.list()
    deleted = kept |> render_info({:tap, :delete}) |> answer_alert("Delete")
    refute find(deleted, :sheet)
    assert LastTime.list() == []
  end

  test "history starts collapsed and refreshes while expanded", %{id: id} do
    {:ok, event} = LastTime.log(id)
    view = mount_screen(LastTimeScreen) |> render_info({:tap, {:details, id}})
    assert text(view) =~ "1 log"
    assert find(view, :box, on_tap: {self(), {:toggle_history, id}})
    assert find(view, :box, on_tap: {self(), {:edit, id}})
    refute find(view, :icon, name: "minus.circle")

    open = render_info(view, {:tap, {:toggle_history, id}})
    assert_renderable(open)
    assert find(open, :box, on_tap: {self(), {:remove_event, event}})
    updated = render_info(open, {:tap, {:yesterday, id}})
    assert text(updated) =~ "2 logs"
    assert [_, _] = find_all(updated, :icon, name: "minus.circle")

    closed = render_info(updated, {:tap, {:toggle_history, id}})
    refute find(closed, :icon, name: "minus.circle")
    assert assigns(closed).history == []

    reopened = render_info(closed, {:tap, {:toggle_history, id}})
    removed = render_info(reopened, {:tap, {:remove_event, event}})
    assert text(removed) =~ "1 log"
    refute find(removed, :box, on_tap: {self(), {:remove_event, event}})
    assert find(removed, :icon, name: "minus.circle")
  end

  test "an empty counter has no history toggle", %{id: id} do
    view = mount_screen(LastTimeScreen) |> render_info({:tap, {:details, id}})
    assert text(view) =~ "No logs yet"
    refute find(view, :box, on_tap: {self(), {:toggle_history, id}})
  end
end
