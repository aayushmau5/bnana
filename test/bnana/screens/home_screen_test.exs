defmodule Bnana.HomeScreenTest do
  use Mob.ScreenCase, async: false

  alias Bnana.HomeScreen

  test "mounts and renders a tree the native layer can draw" do
    view = mount_screen(HomeScreen)
    assert_renderable(view)
  end

  test "shows the local product destinations" do
    view = mount_screen(HomeScreen)

    assert text(view) =~ "Blogs"
    assert text(view) =~ "Memory book"
    assert text(view) =~ "Saved links"
    assert find(view, :button, text: "open the book  →")
    assert find(view, :button, text: "wander in  →")
    assert find(view, :button, text: "follow the trail  →")
    refute find(view, :button, text: "Eva")
  end

  test "uses a native forest hero with a bottom fade" do
    view = mount_screen(HomeScreen)
    image = find(view, :image, id: "home-hero-image", content_mode: "fill")

    assert String.ends_with?(image.props.src, "/priv/images/app-icon-forest.png")
    refute find(view, :web_view)

    assert view
           |> find_all(:box)
           |> Enum.count(&(&1.props[:height] == 2 and is_integer(&1.props[:background]))) == 36
  end

  test "the banner and every fade strip follow the available width" do
    view = mount_screen(HomeScreen)
    banner = find(view, :box, height: 252)
    image = find(view, :image, id: "home-hero-image")
    strips = find_all(view, :box, height: 2)

    for node <- [banner, image | strips] do
      assert node.props.fill_width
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
