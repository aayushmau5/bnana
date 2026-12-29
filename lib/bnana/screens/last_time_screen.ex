defmodule Bnana.LastTimeScreen do
  @moduledoc "A little memory for everyday life."
  use Mob.Screen
  alias Bnana.{LastTime, RemoteUI}

  def mount(_params, _session, socket) do
    refresh_token = make_ref()
    Process.send_after(self(), {:last_time_tick, refresh_token}, 60_000)

    {:ok,
     socket
     |> Mob.Socket.assign(:refresh_token, refresh_token)
     |> Mob.Socket.assign(:items, LastTime.list())
     |> Mob.Socket.assign(:editor, nil)
     |> Mob.Socket.assign(:selected, nil)
     |> Mob.Socket.assign(:history, [])
     |> Mob.Socket.assign(:error, nil)}
  end

  def render(assigns) do
    error = if assigns.error, do: RemoteUI.error(assigns.error), else: []

    ~MOB"""
    <Column background={:background} fill_width={true} fill_height={true}>
      {RemoteUI.header("Last Time", {"plus", "New counter", :new})}
      <Box background={:background} fill_width={true} fill_height={true} align="top">
        <Scroll id="last_time_scroll" background={:background}>
          <Column padding={20} fill_width={true}>
            {if assigns.editor, do: [], else: error}
            {collection(assigns)}
            <Spacer size={24} />
          </Column>
        </Scroll>
      </Box>
      {editor_sheet(assigns.editor, error)}
    </Column>
    """
  end

  def handle_info({:dismiss, :counter}, socket),
    do: {:noreply, Mob.Socket.assign(socket, editor: nil, error: nil)}

  def handle_info({:tap, :back}, %{assigns: %{editor: editor}} = socket) when not is_nil(editor),
    do: handle_info({:dismiss, :counter}, socket)

  def handle_info({:tap, :back}, socket), do: {:noreply, Mob.Socket.pop_screen(socket)}

  def handle_info({:tap, :new}, socket) do
    {:noreply,
     socket
     |> Mob.Socket.assign(:editor, %{id: nil, name: "", rhythm: ""})
     |> Mob.Socket.assign(:error, nil)}
  end

  def handle_info({:change, field, value}, %{assigns: %{editor: editor}} = socket)
      when field in [:name, :rhythm] and is_map(editor) do
    {:noreply, Mob.Socket.assign(socket, :editor, Map.put(editor, field, value))}
  end

  def handle_info({:tap, :save}, socket) do
    editor = socket.assigns.editor

    case LastTime.save(editor.id, editor.name, editor.rhythm) do
      {:ok, _} -> {:noreply, socket |> Mob.Socket.assign(:editor, nil) |> refresh()}
      {:error, message} -> {:noreply, Mob.Socket.assign(socket, :error, message)}
    end
  end

  def handle_info({:tap, {:edit, id}}, socket) do
    item = Enum.find(socket.assigns.items, &(&1["id"] == id))
    editor = %{id: id, name: item["name"], rhythm: to_string(item["interval_days"] || "")}
    {:noreply, Mob.Socket.assign(socket, editor: editor, error: nil)}
  end

  def handle_info({:tap, {:details, id}}, socket) do
    selected = if socket.assigns.selected == id, do: nil, else: id

    {:noreply,
     socket
     |> Mob.Socket.assign(selected: selected, history: [])
     |> refresh()}
  end

  def handle_info({:tap, {:toggle_history, id}}, %{assigns: %{selected: id}} = socket) do
    logs = if socket.assigns.history == [], do: LastTime.history(id), else: []
    {:noreply, Mob.Socket.assign(socket, :history, logs)}
  end

  def handle_info({:tap, {:log, id}}, socket), do: log(socket, id, LastTime.today())

  def handle_info({:tap, {:yesterday, id}}, socket),
    do: log(socket, id, Date.add(LastTime.today(), -1))

  def handle_info({:log_date, id, day}, %{assigns: %{selected: id, editor: nil}} = socket)
      when is_integer(id) and is_binary(day),
      do: log(socket, id, day)

  def handle_info({:tap, {:pin, id}}, socket), do: result(socket, LastTime.pin(id))

  def handle_info({:tap, {:remove_event, id}}, socket),
    do: result(socket, LastTime.undo(id))

  def handle_info({:tap, :delete}, %{assigns: %{editor: %{id: id}}} = socket)
      when is_integer(id) do
    {:noreply,
     Mob.Alert.alert(socket,
       title: "Delete counter?",
       message: "All logs for this counter will also be deleted.",
       buttons: [
         [label: "Cancel", style: :cancel],
         [label: "Delete", style: :destructive, action: :delete_counter]
       ]
     )}
  end

  def handle_info({:alert, :delete_counter}, %{assigns: %{editor: %{id: id}}} = socket)
      when is_integer(id) do
    case LastTime.delete(id) do
      {:ok, _} ->
        {:noreply,
         socket |> Mob.Socket.assign(editor: nil, selected: nil, history: []) |> refresh()}

      {:error, message} ->
        {:noreply, Mob.Socket.assign(socket, :error, message)}
    end
  end

  def handle_info({:last_time_tick, token}, %{assigns: %{refresh_token: token}} = socket) do
    Process.send_after(self(), {:last_time_tick, token}, 60_000)
    error = socket.assigns.error
    {:noreply, socket |> refresh() |> Mob.Socket.assign(:error, error)}
  end

  def handle_info(:refresh_last_time, socket), do: {:noreply, refresh(socket)}
  def handle_info({:tap, :refresh}, socket), do: {:noreply, refresh(socket)}
  def handle_info(_message, socket), do: {:noreply, socket}

  defp log(socket, id, date) do
    case LastTime.log(id, date) do
      {:ok, _event_id} -> {:noreply, socket |> refresh() |> Mob.Alert.toast("Logged")}
      {:error, message} -> {:noreply, Mob.Socket.assign(socket, :error, message)}
    end
  end

  defp result(socket, result) do
    case result do
      {:ok, _} ->
        {:noreply, refresh(socket)}

      {:error, message} ->
        {:noreply, Mob.Socket.assign(socket, :error, message)}
    end
  end

  defp refresh(socket) do
    history =
      if socket.assigns.history == [], do: [], else: LastTime.history(socket.assigns.selected)

    socket
    |> Mob.Socket.assign(:items, LastTime.list())
    |> Mob.Socket.assign(:history, history)
    |> Mob.Socket.assign(:error, nil)
  end

  defp editor_sheet(nil, _error), do: []

  defp editor_sheet(editor, error) do
    title = if editor.id, do: "Edit counter", else: "New counter"

    ~MOB"""
    <Sheet id="counter" detents={[:large]} background={:background} on_dismiss={{self(), :counter}}>
      <Column fill_width={true} fill_height={true}>
        <Row fill_width={true} padding={16} gap={8}>
          <Button
            text="Cancel"
            background={:surface}
            text_color={:on_surface}
            fill_width={false}
            padding={12}
            corner_radius={:radius_pill}
            on_tap={{self(), :back}}
          />
          <Text text={title} weight={1} text_align="center" text_size={17} font_weight="semibold" />
          <Button
            text="Save"
            fill_width={false}
            padding={12}
            corner_radius={:radius_pill}
            font_weight="semibold"
            on_tap={{self(), :save}}
          />
        </Row>
        <Scroll background={:background}>
          <Column padding={20} fill_width={true}>
            {RemoteUI.group([name_field(editor.name), interval_field(editor.rhythm)])}
            <Text
              text="Leave the interval blank to turn off overdue highlighting."
              text_color={:muted}
              text_size={13}
              padding={12}
            />
            {error}
            <Spacer size={20} />
            <Button
              :if={editor.id}
              text="Delete counter"
              text_color={:error}
              background={:surface}
              on_tap={{self(), :delete}}
            />
          </Column>
        </Scroll>
      </Column>
    </Sheet>
    """
  end

  defp name_field(name) do
    ~MOB"""
    <Row fill_width={true} padding_left={16} padding_right={8} gap={12}>
      <Text text="Name" text_size={17} />
      <TextField
        id="last_time_name"
        weight={1}
        text_align="right"
        placeholder="Watered plants"
        background={:surface}
        border_color={:surface}
        padding={12}
        value={name}
        accessibility_label="Counter name"
        on_change={{self(), :name}}
      />
    </Row>
    """
  end

  defp interval_field(rhythm) do
    ~MOB"""
    <Row fill_width={true} padding_left={16} padding_right={16} gap={8}>
      <Text text="Interval" text_size={17} />
      <TextField
        id="last_time_rhythm"
        weight={1}
        text_align="right"
        placeholder="Optional"
        background={:surface}
        border_color={:surface}
        padding={12}
        value={rhythm}
        keyboard="number"
        accessibility_label="Interval in days"
        on_change={{self(), :rhythm}}
      />
      <Text
        :if={rhythm != ""}
        text={if rhythm == "1", do: "day", else: "days"}
        text_color={:muted}
        text_size={17}
      />
    </Row>
    """
  end

  defp collection(assigns) do
    cards = Enum.map(assigns.items, &card(&1, assigns))

    empty =
      if assigns.items == [],
        do: ~MOB(<Text
  text="Tap + to add your first counter."
  font={:default}
  text_size={:xl}
  text_color={:muted}
  padding={:space_lg}
/>),
        else: []

    ~MOB"""
    <Column fill_width={true}>
      <Text
        text="Pin up to three favourites for your home screen."
        text_size={:sm}
        text_color={:muted}
        padding_top={:space_sm}
      />
      <Spacer size={20} />
      {empty}
      {cards}
      {button("Refresh", :refresh)}
    </Column>
    """
  end

  defp card(item, assigns) do
    id = item["id"]
    due = LastTime.due?(item, LastTime.today())
    color = if due, do: :secondary, else: :muted
    elapsed = LastTime.elapsed(item["last_on"], LastTime.today())

    rhythm =
      if item["interval_days"],
        do: "About every #{item["interval_days"]} days" <> if(due, do: " · due again", else: ""),
        else: "Whenever you feel like it"

    pin = if item["pinned"] == 1, do: "Unpin", else: "Pin to widget"
    details = if assigns.selected == id, do: details(item, assigns), else: []

    ~MOB"""
    <Column fill_width={true}>
      <Box background={:surface} corner_radius={:radius_lg} padding={:space_md} fill_width={true}>
        <Column fill_width={true}>
          <Text text={item["name"]} font={:default} text_size={:xl} text_color={:on_surface} />
          <Text
            text={elapsed}
            font={:default}
            text_size={:lg}
            text_color={color}
            padding_top={:space_sm}
          />
          <Text text={rhythm} text_size={:sm} text_color={:muted} padding_top={:space_xs} />
          <Spacer size={12} />
          {button("Did it again", {:log, id}, true)}
          <Row fill_width={true}>
            {button(pin, {:pin, id})}
            <Spacer size={8} />
            {button("History & edit", {:details, id})}
          </Row>
          {details}
        </Column>
      </Box>
      <Spacer size={14} />
    </Column>
    """
  end

  defp details(item, assigns) do
    id = item["id"]

    ~MOB"""
    <Column fill_width={true} gap={12}>
      <Column background={:surface_raised} fill_width={true} corner_radius={:radius_md}>
        <Button
          text="Log yesterday"
          text_color={:primary}
          background={:surface_raised}
          padding={12}
          on_tap={{self(), {:yesterday, id}}}
        />
        <Divider color={:border} thickness={0.5} />
        {Mob.UI.native_view(Bnana.LogDate, id: :last_time_date, counter_id: id)}
      </Column>
      <Column background={:surface_raised} fill_width={true} corner_radius={:radius_md}>
        {history(item, assigns.history)}
        <Divider color={:border} thickness={0.5} />
        {RemoteUI.row("Edit counter", {:edit, id})}
      </Column>
    </Column>
    """
  end

  defp history(%{"log_count" => 0}, _logs) do
    ~MOB"""
    <Text text="No logs yet" text_color={:muted} text_size={16} padding={16} />
    """
  end

  defp history(item, logs) do
    count = item["log_count"]
    label = if count == 1, do: "1 log", else: "#{count} logs"

    ~MOB"""
    <Column fill_width={true}>
      <Box
        fill_width={true}
        padding={16}
        on_tap={{self(), {:toggle_history, item["id"]}}}
        accessibility_role="button"
        accessibility_label={"History, #{label}"}
      >
        <Row fill_width={true} gap={8}>
          <Text text="History" text_size={17} weight={1} />
          <Text text={label} text_size={15} text_color={:muted} />
          <Icon
            name={if logs == [], do: "chevron.down", else: "chevron.up"}
            text_size={13}
            text_color={:muted}
          />
        </Row>
      </Box>
      {Enum.map(logs, &log_row/1)}
    </Column>
    """
  end

  defp log_row(event) do
    date = event["occurred_on"] |> Date.from_iso8601!() |> Calendar.strftime("%b %-d, %Y")

    ~MOB"""
    <Column fill_width={true} padding_left={16}>
      <Divider color={:border} thickness={0.5} />
      <Row fill_width={true}>
        <Text text={date} text_size={16} weight={1} />
        {RemoteUI.icon_button("minus.circle", "Remove log for #{date}", {:remove_event, event["id"]}, :error)}
      </Row>
    </Column>
    """
  end

  defp button(text, tag, primary \\ false) do
    tap = {self(), tag}
    background = if primary, do: :primary, else: :surface
    color = if primary, do: :on_primary, else: :primary
    ~MOB(<Button
  text={text}
  font={:default}
  text_size={:sm}
  background={background}
  text_color={color}
  on_tap={tap}
/>)
  end
end
