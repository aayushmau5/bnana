defmodule Bnana.RemoteUI do
  @moduledoc false

  import Mob.Sigil

  @display_font :default
  @ui_font :default

  def header(title, action \\ nil, subtitle \\ nil) do
    back = {self(), :back}

    trailing =
      case action do
        nil -> ~MOB(<Box width={48} height={48} />)
        %{type: :native_view} = view -> view
        {symbol, label, tag} -> icon_button(symbol, label, tag)
      end

    ~MOB"""
    <Row background={:background} fill_width={true} padding_left={6} padding_right={6}>
      <Box
        width={48}
        height={48}
        align="center"
        on_tap={back}
        accessibility_label="Back"
        accessibility_role="button"
      >
        <Box width={36} height={36} align="center" corner_radius={18} background={:surface}>
          <Icon name="back" text_size={18} text_color={:on_surface} />
        </Box>
      </Box>
      <Column weight={1}>
        <Text
          text={title}
          text_size={17}
          font_weight="semibold"
          text_color={:on_surface}
          text_align="center"
          fill_width={true}
        />
        {header_subtitle(subtitle)}
      </Column>
      {trailing}
    </Row>
    """
  end

  defp header_subtitle(nil), do: []

  defp header_subtitle(text) do
    ~MOB"""
    <Text text={text} text_size={12} text_color={:muted} text_align="center" fill_width={true} />
    """
  end

  def icon_button(symbol, label, tag, color \\ :primary) do
    ~MOB"""
    <Box
      width={48}
      height={48}
      align="center"
      on_tap={{self(), tag}}
      accessibility_label={label}
      accessibility_role="button"
    >
      <Icon name={symbol} text_size={21} text_color={color} />
    </Box>
    """
  end

  def eyebrow(label, inset \\ 12) do
    ~MOB(<Text
  text={label}
  text_size={15}
  font_weight="semibold"
  text_color={:muted}
  padding_left={inset}
/>)
  end

  def group(rows, inset \\ 16) do
    divider = ~MOB"""
    <Column fill_width={true} padding_left={inset}>
      <Divider color={:border} thickness={0.5} />
    </Column>
    """

    content = Enum.intersperse(rows, divider)

    ~MOB"""
    <Column background={:surface} corner_radius={:radius_lg} fill_width={true}>
      {content}
    </Column>
    """
  end

  def menu_row(title, symbol, color, tag, subtitle \\ nil) do
    icon = ~MOB"""
    <Box width={30} height={30} background={color} corner_radius={8} align="center">
      <Icon name={symbol} text_size={16} text_color={:on_primary} />
    </Box>
    """

    row(title, tag, subtitle: subtitle, leading: icon)
  end

  def row(title, tag, opts \\ []) do
    subtitle = opts[:subtitle]
    detail = opts[:detail]
    leading = opts[:leading]
    label = Enum.join(Enum.reject([title, subtitle, detail], &is_nil/1), ", ")

    ~MOB"""
    <Box
      fill_width={true}
      on_tap={{self(), tag}}
      accessibility_label={label}
      accessibility_role="button"
      padding_left={16}
      padding_right={16}
      padding_top={12}
      padding_bottom={12}
    >
      <Row fill_width={true}>
        {leading || []}
        <Spacer :if={leading} size={12} />
        <Column weight={1}>
          <Text
            text={title}
            text_size={17}
            text_color={:on_surface}
            font_weight={if subtitle, do: "semibold", else: "regular"}
          />
          <Text :if={subtitle} text={subtitle} text_size={14} text_color={:muted} padding_top={3} />
        </Column>
        <Spacer size={8} />
        <Text :if={detail} text={detail} text_size={15} text_color={:muted} padding_right={8} />
        <Icon name="chevron.right" text_size={13} text_color={0xFF78787E} />
      </Row>
    </Box>
    """
  end

  def disclosure(title, copy, expanded?, tag) do
    display_font = @display_font
    ui_font = @ui_font
    tap = {self(), tag}
    marker = if expanded?, do: "−", else: "+"

    ~MOB"""
    <Box
      background={:surface_raised}
      corner_radius={:radius_md}
      padding={:space_md}
      fill_width={true}
      on_tap={tap}
    >
      <Row fill_width={true}>
        <Column weight={1}>
          <Text
            text={title}
            text_size={:base}
            font={display_font}
            font_weight="bold"
            text_color={:on_surface}
          />
          <Text
            text={copy}
            text_size={:xs}
            font={ui_font}
            text_color={:muted}
            padding_top={:space_xs}
          />
        </Column>
        <Spacer size={8} />
        <Text text={marker} text_size={:xl} font={ui_font} text_color={:primary} />
      </Row>
    </Box>
    """
  end

  def status_pill(%{status: status} = connection) do
    {label, color} = status_copy(status)
    error = Map.get(connection, :error)
    ui_font = @ui_font

    error_copy =
      if is_binary(error) and error != "" do
        [
          ~MOB(<Text text={error} text_size={:xs} font={ui_font} text_color={:error} padding_top={:space_xs} />)
        ]
      else
        []
      end

    ~MOB"""
    <Box
      background={:surface_raised}
      corner_radius={:radius_md}
      padding={:space_sm}
      fill_width={true}
    >
      <Column fill_width={true}>
        <Row fill_width={true}>
          <Text text="●" text_size={:sm} text_color={color} />
          <Spacer size={8} />
          <Text text={label} text_size={:xs} font={ui_font} text_color={:muted} />
        </Row>
        {error_copy}
      </Column>
    </Box>
    """
  end

  def loading(label \\ "Loading…") do
    font = :default

    ~MOB"""
    <Column fill_width={true} padding={:space_lg}>
      <Progress />
      <Spacer size={12} />
      <Text text={label} text_size={:base} font={font} text_color={:muted} text_align="center" />
    </Column>
    """
  end

  def error(message) do
    font = @ui_font

    ~MOB"""
    <Box
      background={:surface}
      border_color={:error}
      border_width={1}
      corner_radius={:radius_md}
      padding={:space_md}
      fill_width={true}
    >
      <Text text={message} text_size={:sm} font={font} text_color={:error} />
    </Box>
    """
  end

  def format_number(nil), do: "—"

  def format_number(number) when is_integer(number) do
    number
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end

  def format_number(number), do: to_string(number)

  def short_time(value, fallback \\ "")
  def short_time(nil, fallback), do: fallback

  def short_time(value, _fallback) when is_binary(value),
    do: value |> String.slice(0, 16) |> String.replace("T", " ")

  def short_time(value, _fallback), do: to_string(value)

  defp status_copy(:connected), do: {"Connected", 0xFF30D158}
  defp status_copy(:connecting), do: {"Connecting…", :secondary}
  defp status_copy(:needs_secret), do: {"Sign in to Phoenix", :secondary}
  defp status_copy(:suspended), do: {"Paused", :muted}
  defp status_copy(:offline), do: {"Offline", :error}
  defp status_copy(:error), do: {"Connection error", :error}
  defp status_copy(_), do: {"Not connected", :muted}
end
