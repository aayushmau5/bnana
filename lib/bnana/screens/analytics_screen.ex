defmodule Bnana.AnalyticsScreen do
  @moduledoc "Native stats, daily chart, and device breakdowns."

  use Mob.Screen

  alias Bnana.{PhoenixClient, RemoteUI}

  @left 8
  @right 236
  @baseline 138
  @plot_height 126
  @average_color 0xFF30D158
  @display_font :default
  @ui_font :default

  def mount(_params, _session, socket) do
    PhoenixClient.subscribe()
    refresh()

    {:ok,
     socket
     |> Mob.Socket.assign(:stats, nil)
     |> Mob.Socket.assign(daily: nil, period: 30, day_index: nil, day_sheet: false)
     |> Mob.Socket.assign(:devices, nil)
     |> Mob.Socket.assign(:blogs_expanded, false)
     |> Mob.Socket.assign(:error, nil)}
  end

  def render(assigns) do
    content = dashboard(assigns)

    ~MOB"""
    <Column background={:background} fill_width={true} fill_height={true}>
      {RemoteUI.header("Analytics", {"refresh", "Refresh analytics", :refresh})}
      <Box background={:background} fill_width={true} fill_height={true} align="top">
        <Scroll id="analytics_scroll" background={:background}>
          <Column padding={20} fill_width={true}>
            {content}
            <Spacer size={:space_xl} />
          </Column>
        </Scroll>
      </Box>
      {day_sheet(assigns)}
    </Column>
    """
  end

  def handle_info({:tap, :back}, socket), do: {:noreply, Mob.Socket.pop_screen(socket)}

  def handle_info({:tap, {:period, days}}, socket) when days in [7, 30] do
    {:noreply, Mob.Socket.assign(socket, period: days, day_index: nil, day_sheet: false)}
  end

  def handle_info({:drag, :visits, %{x: x}}, %{assigns: %{daily: [_ | _]}} = socket) do
    count = length(window(socket.assigns))
    index = floor((x - @left) / slot_width(count)) |> max(0) |> min(count - 1)
    {:noreply, Mob.Socket.assign(socket, :day_index, index)}
  end

  def handle_info({:tap, :visits}, %{assigns: %{daily: [_ | _]}} = socket) do
    index = socket.assigns[:day_index] || length(window(socket.assigns)) - 1
    {:noreply, Mob.Socket.assign(socket, day_index: index, day_sheet: true)}
  end

  def handle_info({:dismiss, :day}, socket),
    do: {:noreply, Mob.Socket.assign(socket, :day_sheet, false)}

  def handle_info({:tap, :close_day}, socket), do: handle_info({:dismiss, :day}, socket)

  def handle_info({:tap, :refresh}, socket) do
    refresh()
    {:noreply, Mob.Socket.assign(socket, :error, nil)}
  end

  def handle_info({:tap, :toggle_blog_breakdown}, socket) do
    {:noreply, Mob.Socket.assign(socket, :blogs_expanded, !socket.assigns.blogs_expanded)}
  end

  def handle_info({:phoenix_reply, _ref, "stats", "get-all", {:ok, stats}}, socket) do
    {:noreply, socket |> Mob.Socket.assign(:stats, stats) |> Mob.Socket.assign(:error, nil)}
  end

  def handle_info({:phoenix_reply, _ref, "daily-stats", "get-all", {:ok, data}}, socket) do
    {:noreply,
     socket
     |> Mob.Socket.assign(
       daily: Enum.sort_by(data["stats"] || [], & &1["date"]),
       day_index: nil,
       day_sheet: false
     )
     |> Mob.Socket.assign(:error, nil)}
  end

  def handle_info({:phoenix_reply, _ref, "devices", "get-all", {:ok, devices}}, socket) do
    {:noreply, socket |> Mob.Socket.assign(:devices, devices) |> Mob.Socket.assign(:error, nil)}
  end

  def handle_info({:phoenix_reply, _ref, _event, _action, {:error, reason}}, socket) do
    {:noreply,
     Mob.Socket.assign(socket, :error, "Could not load analytics: #{format_reason(reason)}")}
  end

  def handle_info({:phoenix_event, event, _payload}, socket)
      when event in ["stats-updated", "presence-updated"] do
    refresh()
    {:noreply, socket}
  end

  def handle_info({:phoenix_status, %{status: :connected}}, socket) do
    refresh()
    {:noreply, socket}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  def terminate(_reason, _socket) do
    PhoenixClient.unsubscribe()
    :ok
  end

  defp refresh do
    PhoenixClient.request("stats", "get-all")
    PhoenixClient.request("daily-stats", "get-all", %{"slug" => "main", "days" => 30})
    PhoenixClient.request("devices", "get-all")
  end

  defp dashboard(%{stats: nil, daily: nil, devices: nil, error: nil}), do: RemoteUI.loading()

  defp dashboard(assigns) do
    error =
      if assigns.error, do: [RemoteUI.error(assigns.error), ~MOB(<Spacer size={16} />)], else: []

    ~MOB"""
    <Column fill_width={true}>
      {error}
      {daily_section(assigns)}
      <Spacer size={24} />
      {stats_section(assigns.stats)}
      <Spacer size={28} />
      {devices_section(assigns.devices)}
      <Spacer size={24} />
      {blog_breakdown(assigns.stats, assigns.blogs_expanded)}
    </Column>
    """
  end

  defp stats_section(nil), do: RemoteUI.loading("Loading totals…")

  defp stats_section(stats) do
    main = stats["main"] || %{}
    battleship = stats["battleship"] || %{}

    ~MOB"""
    <Column fill_width={true}>
      {RemoteUI.eyebrow("Totals")}
      <Spacer size={10} />
      <Row fill_width={true}>
        {metric_card("Site views", main["views"])}
        <Spacer size={12} />
        {metric_card("Battleship", battleship["views"])}
      </Row>
    </Column>
    """
  end

  defp blog_breakdown(nil, _expanded?), do: []

  defp blog_breakdown(stats, expanded?) do
    blogs = stats["blogs"] || []
    count = length(blogs)
    count_copy = "#{count} individual entries"
    gap = if expanded?, do: ~MOB(<Spacer size={10} />), else: []

    rows =
      if expanded? do
        blogs
        |> Enum.map(&blog_row/1)
        |> Enum.intersperse(~MOB(<Spacer size={10} />))
      else
        []
      end

    ~MOB"""
    <Column fill_width={true}>
      {RemoteUI.eyebrow("Individual blogs")}
      <Spacer size={10} />
      {RemoteUI.disclosure("Blog breakdown", count_copy, expanded?, :toggle_blog_breakdown)}
      {gap}
      {rows}
    </Column>
    """
  end

  defp metric_card(label, value) do
    ~MOB"""
    <Column weight={1} background={:surface} corner_radius={:radius_md} padding={14}>
      <Text text={label} text_size={14} text_color={:muted} />
      <Text
        text={RemoteUI.format_number(value)}
        text_size={24}
        font_weight="bold"
        text_color={:on_surface}
        padding_top={5}
      />
    </Column>
    """
  end

  defp blog_row(blog) do
    title = (blog["slug"] || "blog") |> String.replace_prefix("blog:", "")

    numbers =
      "#{RemoteUI.format_number(blog["views"])} views  ·  #{RemoteUI.format_number(blog["likes"])} likes  ·  #{RemoteUI.format_number(blog["comments"])} comments"

    display_font = @display_font
    ui_font = @ui_font

    ~MOB"""
    <Box background={:surface} corner_radius={:radius_md} padding={:space_md} fill_width={true}>
      <Column fill_width={true}>
        <Text
          text={title}
          text_size={:base}
          font={display_font}
          font_weight="bold"
          text_color={:on_surface}
        />
        <Text
          text={numbers}
          text_size={:xs}
          font={ui_font}
          text_color={:muted}
          padding_top={:space_xs}
        />
      </Column>
    </Box>
    """
  end

  defp visit_count(1), do: "1 visit"
  defp visit_count(value), do: "#{RemoteUI.format_number(value)} visits"

  defp day_label(day), do: "#{day["date"]} · #{visit_count(day["views"] || 0)}"

  defp day_sheet(%{day_sheet: true, day_index: index} = assigns) do
    daily = window(assigns)
    day = Enum.at(daily, index)
    previous = if index > 0, do: Enum.at(daily, index - 1)

    detail =
      if previous do
        delta = (day["views"] || 0) - (previous["views"] || 0)
        "#{if delta > 0, do: "+"}#{delta} vs previous day"
      else
        "First day in this period"
      end

    Bnana.Actions.sheet(
      day_label(day),
      [
        ~MOB(<Text text={detail} font={:default} text_size={:base} text_color={:muted} />),
        Bnana.Actions.button("Done", :close_day)
      ],
      :day
    )
  end

  defp day_sheet(_), do: []

  defp window(assigns), do: Enum.take(assigns.daily, -(assigns[:period] || 30))
  defp slot_width(count), do: (@right - @left) / count

  defp daily_section(%{daily: nil}), do: RemoteUI.loading("Loading visits…")

  defp daily_section(%{daily: []}) do
    ~MOB(<Text text="No visits yet" text_color={:muted} text_size={17} padding={16} />)
  end

  defp daily_section(assigns) do
    daily = window(assigns)
    index = assigns[:day_index]
    period = assigns[:period] || 30
    total = Enum.sum(Enum.map(daily, &(&1["views"] || 0)))
    average = total / length(daily)

    caption =
      if index, do: day_label(Enum.at(daily, index)), else: "Drag to explore · Tap for details"

    days = if length(daily) == 1, do: "1 day", else: "#{length(daily)} days"
    summary = "#{visit_count(total)} in #{days}"

    average_text =
      if average < 10 and average != round(average),
        do: Float.to_string(Float.round(average, 1)),
        else: RemoteUI.format_number(round(average))

    ops = chart_ops(daily, average, index)
    average_color = @average_color

    ~MOB"""
    <Column fill_width={true}>
      <Row fill_width={true} padding={3} background={:surface_raised} corner_radius={11}>
        {segment(7, period)}
        {segment(30, period)}
      </Row>
      <Spacer size={16} />
      <Column
        fill_width={true}
        background={:surface}
        corner_radius={:radius_lg}
        padding_top={16}
        padding_bottom={14}
      >
        <Column fill_width={true} padding_left={16} padding_right={16}>
          <Row fill_width={true}>
            <Box width={16} height={3} corner_radius={1.5} background={average_color} />
            <Spacer size={7} />
            <Text
              text="Daily average"
              text_size={16}
              font_weight="semibold"
              text_color={:on_surface}
            />
          </Row>
          <Row fill_width={true}>
            <Text text={average_text} text_size={34} font_weight="bold" text_color={:on_surface} />
            <Spacer size={6} />
            <Text
              text={if average_text == "1", do: "visit", else: "visits"}
              text_size={17}
              text_color={:muted}
            />
          </Row>
          <Text text={summary} text_size={14} text_color={:muted} />
        </Column>
        <Spacer size={14} />
        <Box align="center" fill_width={true}>
          <Canvas
            width={280}
            height={168}
            draw={ops}
            accessibility_label={summary}
            on_drag={{self(), :visits}}
            on_tap={{self(), :visits}}
          />
        </Box>
        <Spacer size={10} />
        <Text
          text={caption}
          text_size={14}
          text_color={if index, do: :primary, else: :muted}
          fill_width={true}
          text_align="center"
        />
      </Column>
    </Column>
    """
  end

  defp segment(days, period) do
    selected = days == period
    label = "#{days} Days"

    ~MOB"""
    <Column weight={1}>
      <Box
        fill_width={true}
        padding={9}
        corner_radius={9}
        align="center"
        background={if selected, do: 0xFF636366, else: :surface_raised}
        accessibility_label={if selected, do: label <> ", selected", else: label}
        accessibility_role="button"
        on_tap={{self(), {:period, days}}}
      >
        <Text
          text={label}
          text_size={14}
          font_weight={if selected, do: "semibold", else: "regular"}
          text_color={:on_surface}
        />
      </Box>
    </Column>
    """
  end

  defp chart_ops(daily, average, selected) do
    count = length(daily)
    slot = slot_width(count)
    width = min(23, slot * 0.74)
    limit = daily |> Enum.map(&(&1["views"] || 0)) |> Enum.max() |> axis_max()
    height = fn value -> value / limit * @plot_height end

    grid =
      for value <- [limit, div(limit, 2), 0] do
        y = @baseline - height.(value)

        [
          Mob.Canvas.line(@left, y, @right, y, color: :border, width: 1, dash: [3, 2]),
          Mob.Canvas.text(@right + 5, y - 6, RemoteUI.format_number(value),
            color: :muted,
            size: 10
          )
        ]
      end

    bars =
      for {day, i} <- Enum.with_index(daily), value = day["views"] || 0, value > 0 do
        h = max(1, height.(value))
        x = @left + (i + 0.5) * slot
        opacity = if is_nil(selected) or selected == i, do: 1.0, else: 0.35

        Mob.Canvas.rect(x - width / 2, @baseline - h, width, h,
          color: :primary,
          fill: true,
          radius: min(3, width / 2),
          opacity: opacity
        )
      end

    labels =
      for {day, i} <- Enum.with_index(daily), rem(i, ceil(count / 7)) == 0 do
        x = @left + (i + 0.5) * slot
        Mob.Canvas.text(x, 147, axis_label(day, count), color: :muted, size: 11, anchor: :center)
      end

    y = @baseline - height.(average)

    guide =
      if average > 0 do
        [Mob.Canvas.line(@left, y, @right, y, color: @average_color, width: 1.5, dash: [5, 3])]
      else
        []
      end

    List.flatten([grid, bars, labels, guide])
  end

  defp axis_label(day, count) do
    case Date.from_iso8601(day["date"] || "") do
      {:ok, date} when count <= 7 -> Calendar.strftime(date, "%a")
      {:ok, date} -> Integer.to_string(date.day)
      _ -> ""
    end
  end

  defp axis_max(value) when value <= 4, do: 4
  defp axis_max(value) when value <= 10, do: 10
  defp axis_max(value) when value <= 25, do: ceil_to(value, 5)
  defp axis_max(value) when value <= 100, do: ceil_to(value, 20)
  defp axis_max(value) when value <= 500, do: ceil_to(value, 100)
  defp axis_max(value), do: ceil_to(value, 500)

  defp ceil_to(value, step), do: div(value + step - 1, step) * step

  defp devices_section(nil), do: RemoteUI.loading("Reading visitor devices…")

  defp devices_section(devices) do
    categories = [
      {"Browsers", aggregate(devices, "browser")},
      {"Operating systems", aggregate(devices, "os")},
      {"Devices", aggregate(devices, "device")}
    ]

    groups =
      categories
      |> Enum.map(fn {title, entries} -> device_group(title, entries) end)
      |> Enum.intersperse(~MOB(<Spacer size={20} />))

    ~MOB"""
    <Column fill_width={true}>
      {RemoteUI.eyebrow("Visitor devices")}
      <Spacer size={10} />
      {groups}
    </Column>
    """
  end

  defp aggregate(devices, key) do
    devices
    |> Enum.group_by(&(&1[key] || "Unknown"), &(&1["count"] || 0))
    |> Enum.map(fn {label, counts} -> {label, Enum.sum(counts)} end)
    |> Enum.sort_by(&elem(&1, 1), :desc)
  end

  defp device_group(title, entries) do
    total = max(Enum.reduce(entries, 0, fn {_label, count}, sum -> sum + count end), 1)

    rows =
      entries
      |> Enum.take(6)
      |> Enum.map(fn {label, count} -> device_row(label, count, total) end)

    display_font = @display_font

    ~MOB"""
    <Box background={:surface} corner_radius={:radius_md} padding={:space_md} fill_width={true}>
      <Column fill_width={true}>
        <Text
          text={title}
          text_size={:lg}
          font={display_font}
          font_weight="bold"
          text_color={:on_surface}
        />
        <Spacer size={10} />
        {rows}
      </Column>
    </Box>
    """
  end

  defp device_row(label, count, total) do
    ui_font = @ui_font
    fraction = count / total

    ~MOB"""
    <Column fill_width={true}>
      <Row fill_width={true}>
        <Text text={label} text_size={:sm} font={ui_font} text_color={:on_surface} />
        <Spacer />
        <Text
          text={RemoteUI.format_number(count)}
          text_size={:xs}
          font={ui_font}
          text_color={:muted}
        />
      </Row>
      <Spacer size={5} />
      <Progress value={fraction} />
      <Spacer size={10} />
    </Column>
    """
  end

  defp format_reason(reason) when is_binary(reason), do: reason
  defp format_reason(reason), do: inspect(reason)
end
