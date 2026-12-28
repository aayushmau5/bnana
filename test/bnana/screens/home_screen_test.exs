defmodule Bnana.HomeScreenTest do
  use Mob.ScreenCase, async: false

  alias Bnana.HomeScreen

  test "mounts and renders a tree the native layer can draw" do
    view = mount_screen(HomeScreen)
    assert_renderable(view)
  end

  test "every destination has a full-width tap target" do
    view = mount_screen(HomeScreen)

    for tag <- [
          :open_blogs,
          :open_memory_book,
          :open_saved_links,
          :open_last_time,
          :open_photos,
          :open_phoenix
        ] do
      assert find(view, :box, on_tap: {self(), tag}, fill_width: true)
    end

    assert [_, _, _, _, _, _] = find_all(view, :icon, name: "chevron.right")
    assert [_, _, _] = find_all(view, :divider)
  end

  test "public Photos opens independently of the Phoenix socket" do
    view = HomeScreen |> mount_screen() |> render_info({:tap, :open_photos})
    assert navigated_to(view) == Bnana.PhotosScreen
  end

  test "the forest thumbnail stays inside a flexible row" do
    view = mount_screen(HomeScreen)
    image = find(view, :image, content_mode: "fill")
    assert String.ends_with?(image.props.src, "/priv/images/app-icon-forest.png")
    assert image.props.width == image.props.height
    assert find(view, :scroll, id: "home_scroll")

    for node <- find_all(view, :column) ++ find_all(view, :row) do
      refute Map.has_key?(node.props, :width)
    end
  end

  test "opens the blogs dashboard" do
    view = HomeScreen |> mount_screen() |> render_info({:tap, :open_blogs})
    assert navigated_to(view) == Bnana.BlogsScreen
  end

  test "opens memory book" do
    view = HomeScreen |> mount_screen() |> render_info({:tap, :open_memory_book})
    assert navigated_to(view) == Bnana.MemoryBookScreen
  end

  test "opens saved links" do
    view = HomeScreen |> mount_screen() |> render_info({:tap, :open_saved_links})
    assert navigated_to(view) == Bnana.SavedLinksScreen
  end
end
