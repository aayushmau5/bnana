defmodule Bnana.Actions do
  @moduledoc "Shared bottom sheets for short, wrapping groups of actions."

  import Mob.Sigil

  def button(label, tag, color \\ :primary, id \\ nil) do
    tap = {self(), tag}

    button = ~MOB"""
    <Button
      text={label}
      font={:default}
      text_size={16}
      background={:surface_raised}
      text_color={color}
      on_tap={tap}
    />
    """

    if id, do: put_in(button, [:props, :id], id), else: button
  end

  def sheet(title, actions, dismiss \\ :actions) do
    content = ~MOB"""
    <Column fill_width={true} padding={:space_lg}>
      <Text text={title} font={:default} text_size={:xl} text_color={:on_surface} />
      <Spacer size={16} />
      <Wrap fill_width={true} spacing={8} run_spacing={8}>
        {actions}
      </Wrap>
    </Column>
    """

    Mob.UI.sheet(content,
      id: Atom.to_string(dismiss),
      detents: [:content],
      on_dismiss: {self(), dismiss}
    )
  end

  # Return the updated tree first so SwiftUI can dismiss the actions sheet.
  def await_presenter(socket, action) do
    :ok = :bnana_photos_nif.await_presenter()
    Mob.Socket.assign(socket, :pending_presentation, action)
  end

  def confirm(title, tag) do
    sheet(title, [button("Keep", :cancel_delete), button("Delete", tag, :error)])
  end

  def back(%{assigns: %{saving: true}} = socket, _dirty), do: {:stay, socket}
  def back(socket, false), do: {:pop, socket}

  def back(socket, true) do
    {:stay,
     Mob.Alert.alert(socket,
       title: "Discard unsaved changes?",
       buttons: [
         [label: "Keep editing", style: :cancel],
         [label: "Discard", style: :destructive, action: :discard]
       ]
     )}
  end

  def back_button({:pop, socket}), do: {:noreply, Mob.Socket.pop_screen(socket)}
  def back_button({:stay, socket}), do: {:noreply, socket}
end
