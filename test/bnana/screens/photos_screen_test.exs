defmodule Bnana.PhotosScreenTest do
  use Mob.ScreenCase, async: false

  alias Bnana.{PhotoDetailScreen, PhotosScreen}
  alias Bnana.Photos.API

  defmodule TestAdapter do
    def run(request), do: Application.fetch_env!(:bnana, :photo_stub).(request)
  end

  defmodule TestKeychain do
    @behaviour MobSecureStore

    def get("phoenix.aayushsahu.com"), do: Agent.get(__MODULE__, & &1)

    def put("phoenix.aayushsahu.com", token),
      do: Agent.update(__MODULE__, fn _ -> {:ok, token} end)

    def delete("phoenix.aayushsahu.com"), do: Agent.update(__MODULE__, fn _ -> :error end)
  end

  @photo %{
    "id" => 17,
    "caption" => nil,
    "place" => "Pune",
    "taken_at" => "2026-01-01T01:02:03Z",
    "width" => 800,
    "height" => 600
  }
  @account "phoenix.aayushsahu.com"

  setup do
    start_supervised!(%{
      id: TestKeychain,
      start: {Agent, :start_link, [fn -> {:ok, ""} end, [name: TestKeychain]]}
    })

    Application.put_env(:mob_secure_store, :backend, TestKeychain)
    Application.put_env(:bnana, :photo_adapter, TestAdapter)

    on_exit(fn ->
      Application.delete_env(:mob_secure_store, :backend)
      Application.delete_env(:bnana, :photo_adapter)
      Application.delete_env(:bnana, :photo_stub)
    end)

    stub(fn request ->
      case {request.method, request.url.path} do
        {:get, "/api/photos"} ->
          {200, %{photos: [@photo, %{@photo | "id" => 16}]}}

        {:post, "/api/cli/login"} ->
          assert Jason.decode!(request.body) == %{
                   "email" => "test@example.com",
                   "password" => "secret",
                   "device" => "Bnana iOS"
                 }

          {200, %{token: "test-session"}}

        {:patch, "/api/cli/photos/17"} ->
          {200, Map.merge(@photo, Jason.decode!(request.body))}

        {:delete, "/api/cli/photos/17"} ->
          {204, nil}

        {:delete, "/api/cli/logout"} ->
          {204, nil}
      end
    end)

    :ok
  end

  defp stub(callback) do
    owner = self()

    Application.put_env(:bnana, :photo_stub, fn request ->
      assert request.url.host == @account and request.url.scheme == "https"
      assert request.options.redirect == false
      assert request.options.retry == false
      thumbnail = String.ends_with?(request.url.path, "/thumb.webp")
      public = thumbnail or request.url.path in ["/api/photos", "/api/cli/login"]

      assert Req.Request.get_header(request, "authorization") ==
               if(public, do: [], else: ["Bearer test-session"])

      send(owner, {:request, request.method, request.url.path})

      if thumbnail do
        assert request.method == :get

        {request,
         Req.Response.new(
           headers: [{"content-type", "image/webp"}],
           body: <<"RIFF", 4::little-32, "WEBP">>
         )}
      else
        {status, body} = callback.(request)

        {request,
         Req.Response.new(
           status: status,
           headers: [{"content-type", "application/json"}],
           body: if(body, do: Jason.encode!(body), else: "")
         )}
      end
    end)
  end

  defp gallery do
    view = mount_screen(PhotosScreen) |> render_async()
    on_exit(fn -> PhotosScreen.terminate(:normal, view.socket) end)
    view
  end

  defp detail do
    :ok = MobSecureStore.put(@account, "test-session")
    {:ok, photos} = API.list()
    mount_screen(PhotoDetailScreen, %{id: 17, photos: photos, parent: self(), signed_in: true})
  end

  test "Mob owns the responsive gallery and expands the image input to Swift" do
    view = gallery() |> render_info({:photo_input, "width", %{"points" => 390}})
    assert_renderable(view)
    assert find(view, :scroll, lazy: true)
    assert [_, _] = find_all(view, :image, width: 189)
    assert find(view, :text, text: "No caption")
    assert find(view, :box, on_tap: {self(), {:view, 17}})
    assert find(change_size_class(view, {:regular, :regular}), :image, width: 92)
    input = find(view, :native_view, id: :photo_input)
    assert input.props.module == Bnana.Photos.Input
    if Mob.ComponentRegistry.table() == :undefined, do: start_supervised!(Mob.ComponentRegistry)
    {expanded, _} = Mob.Component.expand(tree(view), self(), :no_render)

    assert find(expanded, :native_view,
             module: "Bnana_Photos_Input",
             directory: assigns(view).directory
           )

    {:ok, pid} = Mob.ComponentRegistry.lookup(self(), :photo_input, Bnana.Photos.Input)
    send(pid, {:component_event, "width", ~s({"points": 414})})
    assert_receive {:photo_input, "width", %{"points" => 414}}
    Mob.ComponentRegistry.reconcile(self(), MapSet.new())
    assert navigated_to(render_info(view, {:tap, {:view, 17}})) == PhotoDetailScreen
    assert navigated_to(render_info(view, {:tap, :back})) == {:pop}
  end

  test "the ellipsis owns its native menu and forwards only the current actions" do
    view = gallery()
    assert find(view, :text, text: "2 photos", text_align: "center")
    refute find(view, :button, text: "Sign In")
    assert_received {:request, :get, "/api/photos"}
    if Mob.ComponentRegistry.table() == :undefined, do: start_supervised!(Mob.ComponentRegistry)
    {expanded, _} = Mob.Component.expand(tree(view), self(), :no_render)
    menu = find(expanded, :native_view, id: "photo_options", module: "Bnana_MoreMenu")
    assert menu.props.menu_label == "Photo options"
    assert [%{action: "refresh"}, %{action: "sign_in"}] = menu.props.menu_items

    {:ok, pid} = Mob.ComponentRegistry.lookup(self(), :photo_options, Bnana.MoreMenu)
    send(pid, {:component_event, "select", ~s({"action":"logout"})})
    send(pid, {:component_event, "select", ~s({"action":"refresh"})})
    assert_receive {:tap, :refresh} = action
    refute_received {:tap, :logout}
    Mob.ComponentRegistry.reconcile(self(), MapSet.new())
    view |> render_info(action) |> render_async()
    assert_received {:request, :get, "/api/photos"}
  end

  test "Caption and Place align their labels with the field contents" do
    view = detail()

    for {label, id} <- [{"Caption", "caption-17"}, {"Place", "place-17"}] do
      field = find(view, :text_field, id: id)
      assert field.props.padding == :space_sm
      assert find(view, :text, text: label, padding_left: field.props.padding)
    end
  end

  test "scrolling away and back reuses loaded local tiles, including after refresh" do
    stub(fn _ -> {200, %{photos: for(id <- 1..64, do: %{@photo | "id" => id})}} end)
    view = gallery()
    path = assigns(view).thumbs[1]
    assert File.regular?(path)
    assert find(view, :image, src: path)
    assert_received {:request, :get, "/uploads/photos/1/thumb.webp"}
    refute_received {:request, :get, "/uploads/photos/52/thumb.webp"}

    view = render_info(view, {:scroll, :photos, %{y: 3950}})
    assert MapSet.size(assigns(view).fetching) == 4
    view = render_async(view)
    assert_received {:request, :get, "/uploads/photos/52/thumb.webp"}

    view =
      view
      |> render_info({:scroll, :photos, %{y: 0, phase: :ended}})
      |> render_info({:tap, :refresh})
      |> render_async()

    assert find(view, :image, src: path)
    refute_received {:request, :get, "/uploads/photos/1/thumb.webp"}
    render_info(view, {:photo_deleted, 1})
    refute File.exists?(path)
  end

  test "login refuses to create a session without the protected Keychain item" do
    :ok = MobSecureStore.delete(@account)
    assert {:error, :keychain} = API.login("test@example.com", "secret")
    refute_received {:request, :post, "/api/cli/login"}
    assert :error = MobSecureStore.get(@account)
  end

  test "a session already in MobSecureStore restores the gallery without signing in again" do
    :ok = MobSecureStore.put(@account, "test-session")
    view = gallery()
    assert assigns(view).signed_in
    refute inspect(assigns(view)) =~ "test-session"
    refute_received {:request, :post, "/api/cli/login"}
  end

  test "sign-in keeps only session status on the screen and logout revokes it" do
    view = gallery() |> render_info({:tap, :sign_in})
    assert find(view, :text_field, secure: true)

    view =
      view
      |> render_info({:change, :email, " test@example.com "})
      |> render_info({:change, :password, "secret"})
      |> render_info({:tap, :authenticate})
      |> render_async()

    assert assigns(view).signed_in
    assert assigns(view).login == nil
    refute inspect(assigns(view)) =~ "test-session"
    assert API.signed_in?()
    refute find(view, :button, text: "Sign Out")
    menu = find(view, :native_view, id: :photo_options)
    assert [_, %{title: "Sign Out", action: :logout, destructive: true}] = menu.props.items
    view = view |> render_info({:tap, :logout}) |> render_async()
    refute assigns(view).signed_in
    refute API.signed_in?()
    assert {:ok, ""} = MobSecureStore.get(@account)
    assert_received {:request, :delete, "/api/cli/logout"}

    assert :ok = API.login("test@example.com", "secret")
    assert API.signed_in?()
  end

  test "a late PATCH cannot overwrite newer edits or navigate too early" do
    view = detail()
    assert_renderable(view)
    assert find(view, :box, on_swipe: {self(), :photo})
    zoom = render_info(view, {:tap, :zoom})
    assert find(zoom, :image, zoomable: true)
    view = zoom |> render_info({:tap, :back}) |> render_info({:change, {:caption, 17}, "First"})
    {token, _} = assigns(view).timer

    view =
      view
      |> render_info({:save, token})
      |> render_info({:change, {:caption, 17}, "Second"})
      |> render_info({:swipe, :photo, :left})
      |> render_async()

    assert_received {:photo_updated, %{id: 17, caption: "First"}}
    assert_received {:photo_updated, %{id: 17, caption: "Second"}}
    assert assigns(view).photo.id == 16
    view = render_info(view, {:swipe, :photo, :right})
    assert assigns(view).draft.caption == "Second"

    view =
      view
      |> render_info({:change, {:place, 17}, "Mumbai"})
      |> render_info({:tap, :back})
      |> render_async()

    assert_received {:photo_updated, %{place: "Mumbai"}}
    assert navigated_to(view) == {:pop}
  end

  test "validation and expired sessions keep the unsaved draft and block navigation" do
    view =
      detail()
      |> render_info({:change, {:caption, 17}, String.duplicate("x", 1001)})
      |> render_info({:tap, :next})
      |> render_async()

    assert assigns(view).photo.id == 17
    assert assigns(view).error == API.message(:caption)
    refute_received {:request, :patch, _}
    stub(fn _ -> {401, %{}} end)

    view =
      view
      |> render_info({:change, {:caption, 17}, "Keep me"})
      |> render_info({:tap, :back})
      |> render_async()

    assert assigns(view).draft.caption == "Keep me"
    refute API.signed_in?()
    assert {:ok, ""} = MobSecureStore.get(@account)
    assert_received {:photo_session, false}
    assert find(view, :button, text: "Sign In to Edit")
    assert find(view, :button, text: "Discard Changes")
  end

  test "delete requires confirmation and notifies the gallery" do
    view = detail() |> render_info({:tap, :delete})
    refute_received {:request, :delete, _}
    view = view |> render_info({:alert, :delete}) |> render_async()
    assert_received {:photo_deleted, 17}
    assert navigated_to(view) == {:pop}
  end

  test "only staged JPEGs upload on explicit publish, with failed files retained" do
    :ok = MobSecureStore.put(@account, "test-session")
    view = gallery()
    dir = assigns(view).directory
    names = for n <- 1..2, do: String.duplicate(to_string(n), 36) <> ".jpg"
    [first, second] = for name <- names, do: Path.join(dir, name)
    File.write!(first, "first image")
    File.write!(second, "second image")
    invalid = render_info(view, {:photo_input, "ready", %{"names" => ["../outside.jpg"]}})
    assert assigns(invalid).files == []
    view = render_info(view, {:photo_input, "ready", %{"names" => names}})
    refute_received {:request, :post, _}

    stub(fn req ->
      body = req.body |> Enum.to_list() |> IO.iodata_to_binary()
      assert body =~ ~s(name="file"; filename="photo.jpg")
      assert body =~ "image/jpeg"
      assert Req.Request.get_header(req, "content-length") == [to_string(byte_size(body))]
      if body =~ "first image", do: {201, %{@photo | "id" => 21}}, else: {422, %{}}
    end)

    view = view |> render_info({:tap, :publish}) |> render_async()
    assert_received {:progress, _, 100}
    assert assigns(view).files == [second]
    assert Enum.any?(assigns(view).photos, &(&1.id == 21))
    refute File.exists?(first)
    assert File.exists?(second)
    render_info(view, {:tap, :clear})
    refute File.exists?(second)
  end

  test "stopping after the current photo keeps the rest staged without another request" do
    :ok = MobSecureStore.put(@account, "test-session")
    view = gallery()
    names = for n <- 1..2, do: String.duplicate(to_string(n), 36) <> ".jpg"
    for name <- names, do: File.write!(Path.join(assigns(view).directory, name), "jpeg")
    stub(fn _ -> {201, %{@photo | "id" => 22}} end)

    view =
      view
      |> render_info({:photo_input, "ready", %{"names" => names}})
      |> render_info({:tap, :publish})
      |> render_info({:tap, :stop})
      |> render_async()

    assert_received {:request, :post, "/api/cli/photos"}
    refute_received {:request, :post, "/api/cli/photos"}
    assert [remaining] = assigns(view).files
    assert Path.basename(remaining) == List.last(names)
    assert File.exists?(remaining)
    PhotosScreen.terminate(:normal, view.socket)
    refute File.exists?(remaining)
  end

  test "an unsuccessful refresh keeps existing photos visible" do
    view = gallery()
    stub(fn _ -> {503, %{}} end)

    view =
      view
      |> render_info({:scroll, :photos, %{y: -100}})
      |> render_info({:scroll, :photos, %{phase: :ended}})
      |> render_async()

    assert [_, _] = assigns(view).photos
    assert assigns(view).error == API.message({:http, 503})
    refute assigns(view).loading
  end
end
