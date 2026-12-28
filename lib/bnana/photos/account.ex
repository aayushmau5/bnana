defmodule Bnana.Photos.Account do
  @moduledoc "Phoenix sign-in sheet shared by the gallery and editor."
  import Mob.Sigil
  alias Bnana.Photos.API
  alias Mob.Socket

  def open(socket),
    do: Socket.assign(socket, :login, %{email: "", password: "", error: nil, busy: false})

  def handle({:change, key, value}, %{assigns: %{login: login}} = socket)
      when key in [:email, :password] and is_map(login) and not login.busy do
    Socket.assign(socket, :login, Map.put(login, key, value))
  end

  def handle({:tap, :authenticate}, %{assigns: %{login: %{busy: false} = login}} = socket) do
    %{email: email, password: password} = login

    socket
    |> Socket.assign(:login, %{login | password: "", busy: true, error: nil})
    |> Socket.start_async(:login, fn -> API.login(email, password) end)
  end

  def handle({:dismiss, :login}, socket), do: Socket.assign(socket, :login, nil)
  def handle(_, socket), do: socket

  def result({:ok, :ok}, socket),
    do: Socket.assign(socket, signed_in: true, login: nil, error: nil)

  def result(_, %{assigns: %{login: nil}} = socket), do: socket

  def result(result, socket) do
    reason =
      case result do
        {:ok, {:error, why}} -> why
        _ -> :network
      end

    Socket.assign(socket, :login, %{
      socket.assigns.login
      | busy: false,
        error: API.message(reason)
    })
  end

  def sheet(nil), do: []

  def sheet(login) do
    action =
      if login.busy,
        do: ~MOB(<Text text="Signing in…" text_color={:muted} />),
        else: Bnana.Actions.button("Sign In", :authenticate)

    content = ~MOB"""
    <Column fill_width={true} padding={20} gap={12}>
      <Text
        text="Sign in to Phoenix"
        text_size={:xl}
        font_weight="semibold"
        text_color={:on_surface}
      />
      <TextField
        id="photos_email"
        placeholder="Email"
        value={login.email}
        keyboard="email"
        text_content_type="username"
        on_change={{self(), :email}}
      />
      <TextField
        id="photos_password"
        placeholder="Password"
        value={login.password}
        secure={true}
        text_content_type="password"
        on_change={{self(), :password}}
      />
      {if login.error, do: Mob.UI.text(text: login.error, text_color: :error), else: []}
      {action}
    </Column>
    """

    Mob.UI.sheet(content, id: "photos_login", detents: [:content], on_dismiss: {self(), :login})
  end
end
