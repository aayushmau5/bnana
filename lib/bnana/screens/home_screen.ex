defmodule Bnana.HomeScreen do
  @moduledoc "Landing screen for Bnana."
  use Mob.Screen

  @regular_font "PlayfairDisplay-Regular"
  @italic_font "PlayfairDisplay-Italic"
  @mono_font "ShareTechMono-Regular"
  @hero_width 430
  @hero_height 252
  @fade_steps 36
  @fade_step_height 2

  def mount(_params, _session, socket) do
    {:ok, socket}
  end

  def render(_assigns) do
    regular_font = @regular_font
    italic_font = @italic_font
    mono_font = @mono_font
    hero_path = Bnana.App.priv_path("images/app-icon-forest.png")

    ~MOB"""
    <Scroll background={:background}>
      <Column background={:background} fill_width={true}>
        {hero(hero_path, regular_font, italic_font)}
        <Column background={:background} padding={:space_lg} fill_width={true}>
          <Spacer size={8} />
          <Box
            background={:surface}
            border_color={:border}
            border_width={1}
            corner_radius={:radius_lg}
            padding={:space_lg}
          >
            <Column fill_width={true}>
              <Row fill_width={true}>
                <Text
                  text="DAILY PAGES"
                  text_size={:xs}
                  font={mono_font}
                  text_color={:secondary}
                  letter_spacing={1.4}
                />
                <Spacer />
                <Row>
                  <Text text="· " text_size={:sm} text_color={:primary} />
                  <Icon name="book.closed" text="Memory book" text_size={:sm} text_color={:primary} />
                  <Text text=" ·" text_size={:sm} text_color={:primary} />
                </Row>
              </Row>
              <Spacer size={22} />
              <Text
                text="Memory book"
                text_size={36.0}
                font={regular_font}
                font_weight="bold"
                text_color={:on_surface}
              />
              <Text
                text="Small days, kept gently."
                text_size={:base}
                font={italic_font}
                text_color={:muted}
                line_height={1.4}
                padding_top={:space_xs}
              />
              <Spacer size={24} />
              {nav_button("open the book  →", :open_memory_book)}
            </Column>
          </Box>
          <Spacer size={16} />
          <Box
            background={:surface}
            border_color={:border}
            border_width={1}
            corner_radius={:radius_lg}
            padding={:space_lg}
          >
            <Column fill_width={true}>
              <Row fill_width={true}>
                <Text
                  text="EVERYDAY MEMORY"
                  text_size={:xs}
                  font={mono_font}
                  text_color={:secondary}
                  letter_spacing={1.4}
                />
                <Spacer />
                <Row>
                  <Text text="· " text_size={:sm} text_color={:primary} />
                  <Icon name="clock" text="Last time" text_size={:sm} text_color={:primary} />
                  <Text text=" ·" text_size={:sm} text_color={:primary} />
                </Row>
              </Row>
              <Spacer size={22} />
              <Text
                text="Last time"
                text_size={36.0}
                font={regular_font}
                font_weight="bold"
                text_color={:on_surface}
              />
              <Text
                text="A little memory for everyday life."
                text_size={:base}
                font={italic_font}
                text_color={:muted}
                line_height={1.4}
                padding_top={:space_xs}
              />
              <Spacer size={24} />
              {nav_button("remember when  →", :open_last_time)}
            </Column>
          </Box>
          <Spacer size={16} />
          <Box
            background={:surface}
            border_color={:border}
            border_width={1}
            corner_radius={:radius_lg}
            padding={:space_lg}
          >
            <Column fill_width={true}>
              <Row fill_width={true}>
                <Text
                  text="CURRENTLY GROWING"
                  text_size={:xs}
                  font={mono_font}
                  text_color={:secondary}
                  letter_spacing={1.4}
                />
                <Spacer />
                <Text text="· ✦ ·" text_size={:sm} text_color={:primary} />
              </Row>
              <Spacer size={22} />
              <Text
                text="Blogs"
                text_size={36.0}
                font={regular_font}
                font_weight="bold"
                text_color={:on_surface}
              />
              <Text
                text="Unfinished, unhurried, and saved before they wander off."
                text_size={:base}
                font={italic_font}
                text_color={:muted}
                line_height={1.4}
                padding_top={:space_xs}
              />
              <Spacer size={24} />
              {nav_button("wander in  →", :open_blogs)}
            </Column>
          </Box>
          <Spacer size={16} />
          <Box
            background={:surface}
            border_color={:border}
            border_width={1}
            corner_radius={:radius_lg}
            padding={:space_lg}
          >
            <Column fill_width={true}>
              <Row fill_width={true}>
                <Text
                  text="PHOENIX WINDOW"
                  text_size={:xs}
                  font={mono_font}
                  text_color={:secondary}
                  letter_spacing={1.4}
                />
                <Spacer />
                <Text text="· ❖ ·" text_size={:sm} text_color={:primary} />
              </Row>
              <Spacer size={16} />
              <Text
                text="Site tools"
                text_size={32.0}
                font={regular_font}
                font_weight="bold"
                text_color={:on_surface}
              />
              <Text
                text="Stats, notes, pastes, comments and messages. Live from Phoenix."
                text_size={:base}
                font={italic_font}
                text_color={:muted}
                line_height={1.4}
                padding_top={:space_xs}
              />
              <Spacer size={20} />
              {nav_button("open the window  →", :open_phoenix)}
            </Column>
          </Box>
          <Spacer size={16} />
          <Box
            background={:surface}
            border_color={:border}
            border_width={1}
            corner_radius={:radius_lg}
            padding={:space_lg}
          >
            <Column fill_width={true}>
              <Row fill_width={true}>
                <Text
                  text="POCKET TRAIL"
                  text_size={:xs}
                  font={mono_font}
                  text_color={:secondary}
                  letter_spacing={1.4}
                />
                <Spacer />
                <Text text="· ↝ ·" text_size={:sm} text_color={:primary} />
              </Row>
              <Spacer size={16} />
              <Text
                text="Saved links"
                text_size={32.0}
                font={regular_font}
                font_weight="bold"
                text_color={:on_surface}
              />
              <Text
                text="A quiet trail back to things worth keeping."
                text_size={:base}
                font={italic_font}
                text_color={:muted}
                line_height={1.4}
                padding_top={:space_xs}
              />
              <Spacer size={20} />
              {nav_button("follow the trail  →", :open_saved_links)}
            </Column>
          </Box>
          <Spacer size={24} />
        </Column>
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

  def handle_info({:tap, :open_saved_links}, socket) do
    {:noreply, Mob.Socket.push_screen(socket, Bnana.SavedLinksScreen)}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  defp hero(image_path, regular_font, italic_font) do
    width = @hero_width
    height = @hero_height

    ~MOB"""
    <Box background={:background} width={width} height={height} align="bottom">
      <Image
        id="home-hero-image"
        src={image_path}
        width={width}
        height={height}
        content_mode="fill"
      />
      <Column>
        {fade_strips()}
      </Column>
      <Column fill_width={true} fill_height={true} padding={:space_lg}>
        <Spacer />
        <Row fill_width={true} align="bottom">
          <Column>
            <Text
              text="bnana."
              text_size={48.0}
              font={regular_font}
              font_weight="bold"
              text_color={:on_surface}
            />
            <Text
              text="a small place for you :)"
              text_size={:lg}
              font={italic_font}
              text_color={:muted}
              line_height={1.35}
              padding_top={:space_xs}
            />
          </Column>
          <Spacer />
          <Text text="✦" text_size={26.0} text_color={:secondary} />
        </Row>
      </Column>
    </Box>
    """
  end

  defp fade_strips do
    width = @hero_width
    step_height = @fade_step_height

    for step <- 1..@fade_steps do
      alpha = round(255 * step / @fade_steps)
      color = alpha * 0x01000000 + 0x121212

      ~MOB(<Box background={color} width={width} height={step_height} />)
    end
  end

  defp nav_button(label, tag) do
    tap = {self(), tag}
    display_font = @mono_font

    ~MOB(<Button
  text={label}
  text_color={:on_primary}
  text_size={:base}
  font={display_font}
  background={:primary}
  on_tap={tap}
/>)
  end
end
