defmodule Bnana.MemoryBookFlowTest do
  use Mob.ScreenCase, async: false

  alias Bnana.{Memories, Memory, MemoryBookEditorScreen, MemoryBookScreen, MemoryScreen, Repo}

  setup_all do
    previous_data_dir = System.get_env("MOB_DATA_DIR")

    data_dir =
      Path.join(System.tmp_dir!(), "bnana_memories_#{System.unique_integer([:positive])}")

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

    {:ok, data_dir: data_dir}
  end

  setup do
    Repo.delete_all(Memory)
    :ok
  end

  test "keeps text-only and photographed memories in newest-first order", %{data_dir: data_dir} do
    source = Path.join(data_dir, "camera.jpg")
    File.write!(source, "pretend jpeg")

    assert {:ok, older} =
             Memories.create_memory(%{body: "An older day", memory_date: ~D[2026-09-02]})

    assert {:ok, newer} =
             Memories.create_memory(%{
               body: "A day worth keeping",
               memory_date: ~D[2026-09-04],
               photo_source: source
             })

    assert [^newer, ^older] = Memories.list_memories()
    assert newer.photo_path != source
    assert File.read!(newer.photo_path) == "pretend jpeg"
    assert is_nil(older.photo_path)
  end

  test "the book opens an empty composer" do
    view = mount_screen(MemoryBookScreen)

    assert_renderable(view)
    assert text(view) =~ "The first page is waiting."

    view = render_info(view, {:tap, :new_memory})
    assert navigated_to(view) == MemoryBookEditorScreen
  end

  test "shows one date beside all memories from that day" do
    assert {:ok, first} =
             Memories.create_memory(%{body: "Morning light", memory_date: ~D[2026-09-04]})

    assert {:ok, _second} =
             Memories.create_memory(%{body: "Evening walk", memory_date: ~D[2026-09-04]})

    view = mount_screen(MemoryBookScreen)

    assert [_date] = find_all(view, :text, text: "04")
    assert [_first, _second] = find_all(view, :icon, name: "chevron.right")

    view = render_info(view, {:tap, {:view_memory, first.id}})
    assert navigated_to(view) == MemoryScreen
  end

  test "wide windows keep a memory beside the list through resize and deletion" do
    {:ok, memory} = Memories.create_memory(%{body: "A wide window"})
    view = mount_screen(MemoryBookScreen, %{}, %{}, size_class: {:regular, :regular})
    view = render_info(view, {:tap, {:view_memory, memory.id}})
    assert_renderable(view)
    assert find(view, :row, id: "list_detail")
    assert find(view, :button, text: "Delete memory")
    refute navigated_to(view)
    view = change_size_class(view, {:compact, :regular})
    refute find(view, :row, id: "list_detail")
    view = change_size_class(view, {:regular, :regular})
    view = view |> render_info({:tap, :delete_memory}) |> render_info({:tap, :confirm_delete})
    refute navigated_to(view)
    assert assigns(view).memories == []
    refute find(view, :button, text: "Delete memory")
  end

  test "the composer accepts a selected photo and saves the memory", %{data_dir: data_dir} do
    source = Path.join(data_dir, "mob_pick_chosen.jpg")
    File.write!(source, <<0x89, "PNG\r\n", 0x1A, "\n", 0::32>>)

    view = mount_screen(MemoryBookEditorScreen, %{parent: self()})
    assert_renderable(view)
    assert find(view, :web_view)
    view = render_info(view, {:tap, :add_photo})
    assert_renderable(view)
    assert [%{kind: :action_sheet, buttons: buttons}] = alerts(view)
    assert Enum.map(buttons, & &1.label) == ["Take a photo", "Choose from Photos", "Cancel"]
    view = answer_alert(view, "Cancel")
    assert alerts(view) == []

    view =
      render_info(view, {
        :webview,
        :message,
        %{"event" => "change", "body" => "A tiny memory worth keeping."}
      })

    view =
      render_info(view, {
        :photos,
        :picked,
        [%{type: :image, path: source, name: "chosen.png", size: 12}]
      })

    assert assigns(view).photo_source == source
    assert find(view, :image, zoomable: true)
    assert find(view, :image, content_mode: "fit")

    _view = view |> render_info({:tap, :save_memory}) |> render_async()
    assert_received :refresh_memories

    assert [%Memory{body: "A tiny memory worth keeping.", photo_path: stored}] =
             Memories.list_memories()

    assert Path.extname(stored) == ".png"
    assert File.read!(stored) == File.read!(source)
  end

  test "the Mob picker can be cancelled and videos cannot replace a photo", %{data_dir: data_dir} do
    Application.put_env(:mob_photos, :nif, MobPhotos.Fake)
    on_exit(fn -> Application.delete_env(:mob_photos, :nif) end)

    view = mount_screen(MemoryBookEditorScreen)
    view = view |> render_info({:tap, :add_photo}) |> answer_alert("Choose from Photos")
    assert assigns(view).photo_action == :photos
    assert_received {:photos, :cancelled} = event
    view = render_info(view, event)
    assert assigns(view).photo_action == nil

    path = Path.join(data_dir, "video.jpg")
    File.write!(path, "video named like a photo")
    view = render_info(view, {:photos, :picked, [%{type: :video, path: path}]})
    assert assigns(view).photo_source == nil
  end

  test "camera results attach safely and cancellation clears the in-flight state", %{
    data_dir: data_dir
  } do
    source = Path.join(data_dir, "camera.jpg")
    File.write!(source, "pretend jpeg")

    view = mount_screen(MemoryBookEditorScreen)
    view = %{view | socket: Mob.Socket.assign(view.socket, :photo_action, :camera)}
    view = render_info(view, {:camera, :cancelled})

    assert assigns(view).photo_action == nil
    assert assigns(view).photo_source == nil

    view = render_info(view, {:camera, :photo, %{path: source, width: 1200, height: 900}})

    assert assigns(view).photo_action == nil
    assert assigns(view).photo_source == source
  end

  test "the writing area hides photo actions while the keyboard is open" do
    view = mount_screen(MemoryBookEditorScreen)
    assert find(view, :button, text: "Keep this memory")

    view = render_info(view, {:webview, :message, %{"event" => "keyboard", "open" => true}})
    refute find(view, :button, text: "Keep this memory")
    refute find(view, :button, text: "Add photo")

    view = render_info(view, {:webview, :message, %{"event" => "keyboard", "open" => false}})
    assert find(view, :button, text: "Keep this memory")
  end

  test "deletes a memory and its stored photo from the reading view", %{data_dir: data_dir} do
    source = Path.join(data_dir, "delete-me.jpg")
    File.write!(source, "pretend jpeg")

    assert {:ok, memory} =
             Memories.create_memory(%{
               body: "A memory to remove",
               photo_source: source,
               memory_date: ~D[2026-09-04]
             })

    stored_photo = memory.photo_path
    view = mount_screen(MemoryScreen, %{id: memory.id, parent: self()})

    assert_renderable(view)
    assert find(view, :button, text: "Delete memory")

    view = render_info(view, {:tap, :delete_memory})
    assert text(view) =~ "Delete this memory and its photo?"

    view = render_info(view, {:tap, :confirm_delete})

    assert_received :refresh_memories
    assert navigated_to(view) == {:pop}
    assert Memories.get_memory(memory.id) == nil
    refute File.exists?(stored_photo)
  end

  test "rejects missing and malformed photo sources instead of copying them" do
    assert {:error, :invalid_photo} =
             Memories.create_memory(%{
               body: "No ghost photos",
               photo_source: "/missing/photo.jpg"
             })

    assert {:error, :invalid_photo} =
             Memories.create_memory(%{body: "No malformed payloads", photo_source: %{path: nil}})

    assert Memories.list_memories() == []
  end
end
