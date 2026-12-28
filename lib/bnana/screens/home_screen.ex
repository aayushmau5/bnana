defmodule Bnana.HomeScreen do
  @moduledoc "Landing screen for Bnana."
  use Mob.Screen

  alias Bnana.RemoteUI

  def mount(_params, _session, socket), do: {:ok, socket}

  def render(_assigns) do
    forest = Bnana.App.priv_path("images/app-icon-forest.png")

    cover =
      ~MOB(<Image src={forest} width={58} height={58} content_mode="fill" corner_radius={29} />)

    journal =
      RemoteUI.row("Memory Book", :open_memory_book,
        leading: cover,
        subtitle: "Photos and journal entries"
      )

    library = [
      RemoteUI.menu_row("Last Time", "clock.fill", 0xFFFF9500, :open_last_time),
      RemoteUI.menu_row("Blogs", "square.and.pencil", 0xFF5856D6, :open_blogs),
      RemoteUI.menu_row("Saved Links", "link", 0xFF007AFF, :open_saved_links)
    ]

    photos = RemoteUI.menu_row("Photos", "photo.stack.fill", 0xFF32ADE6, :open_photos)

    phoenix =
      RemoteUI.menu_row(
        "Phoenix",
        "flame.fill",
        0xFFFF453A,
        :open_phoenix,
        "Analytics, notes and messages"
      )

    ~MOB"""
    <Scroll id="home_scroll" background={:background}>
      <Column fill_width={true} padding={20}>
        <Text
          text="Bnana"
          text_size={34}
          font_weight="bold"
          text_color={:on_surface}
          padding_bottom={20}
        />
        {RemoteUI.group([journal])}
        <Spacer size={28} />
        {RemoteUI.eyebrow("Library")}
        <Spacer size={8} />
        {RemoteUI.group(library, 58)}
        <Spacer size={28} />
        {RemoteUI.eyebrow("Website")}
        <Spacer size={8} />
        {RemoteUI.group([photos, phoenix], 58)}
        <Spacer size={40} />
      </Column>
    </Scroll>
    """
  end

  def handle_info({:tap, :open_last_time}, socket) do
    {:noreply, Mob.Socket.push_screen(socket, Bnana.LastTimeScreen)}
  end

  def handle_info({:tap, :open_blogs}, socket) do
    {:noreply, Mob.Socket.push_screen(socket, Bnana.BlogsScreen)}
  end

  def handle_info({:tap, :open_memory_book}, socket) do
    {:noreply, Mob.Socket.push_screen(socket, Bnana.MemoryBookScreen)}
  end

  def handle_info({:tap, :open_phoenix}, socket) do
    {:noreply, Mob.Socket.push_screen(socket, Bnana.PhoenixScreen)}
  end

  def handle_info({:tap, :open_photos}, socket) do
    {:noreply, Mob.Socket.push_screen(socket, Bnana.PhotosScreen)}
  end

  def handle_info({:tap, :open_saved_links}, socket) do
    {:noreply, Mob.Socket.push_screen(socket, Bnana.SavedLinksScreen)}
  end

  def handle_info(_message, socket), do: {:noreply, socket}
end
