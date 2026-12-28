defmodule Bnana.Photos.API do
  @moduledoc "Public Phoenix feed and authenticated photo management over HTTPS."

  @origin "https://phoenix.aayushsahu.com"
  @account "phoenix.aayushsahu.com"
  @limit 30_000_000

  def image_url(%{id: id}, size) when is_integer(id) and size in [:full, :thumb],
    do: "#{@origin}/uploads/photos/#{id}/#{size}.webp"

  def thumbnail(id, directory) when is_integer(id) do
    path = Path.join(directory, "#{id}.webp")

    case request(:get, "/uploads/photos/#{id}/thumb.webp", nil,
           headers: [accept: "image/webp"],
           decode_body: false,
           request_timeout: 12_000
         ) do
      {:ok, <<"RIFF", _::32, "WEBP", _::binary>> = data} ->
        with :ok <- File.write(path, data), do: {:ok, path}

      _ ->
        {:error, :thumbnail}
    end
  end

  def list do
    case request(:get, "/api/photos") do
      {:ok, %{"photos" => rows}} when is_list(rows) -> decode_all(rows, [])
      {:ok, _} -> {:error, :invalid}
      error -> error
    end
  end

  defp decode_all([], acc), do: {:ok, Enum.reverse(acc)}

  defp decode_all([row | rest], acc) do
    with {:ok, photo} <- decode(row), do: decode_all(rest, [photo | acc])
  end

  def signed_in?, do: match?({:ok, token} when token != "", MobSecureStore.get(@account))

  # AppDelegate reserves the unlocked-only Keychain item. Never create one
  # with the plugin's default protection, even if setup failed during boot.
  def login(email, password) do
    case MobSecureStore.get(@account) do
      {:ok, _} -> authenticate(email, password)
      _ -> {:error, :keychain}
    end
  end

  defp authenticate(email, password) do
    credentials = %{email: String.trim(email), password: password, device: "Bnana iOS"}

    case request(:post, "/api/cli/login", nil, json: credentials) do
      {:ok, %{"token" => token}} when is_binary(token) and token != "" ->
        case MobSecureStore.put(@account, token) do
          :ok ->
            :ok

          _ ->
            request(:delete, "/api/cli/logout", token)
            {:error, :keychain}
        end

      {:ok, _} ->
        {:error, :invalid}

      error ->
        error
    end
  end

  def logout do
    with {:ok, token} when token != "" <- MobSecureStore.get(@account),
         :ok <- clear_session() do
      case request(:delete, "/api/cli/logout", token) do
        {:ok, _} -> :ok
        {:error, :expired} -> :ok
        _ -> {:error, :revoke}
      end
    else
      {:ok, ""} -> :ok
      _ -> {:error, :keychain}
    end
  end

  # Keep the item's protection when signing out and signing back in.
  defp clear_session, do: MobSecureStore.put(@account, "")

  def update(id, %{caption: caption, place: place}) when is_integer(id) do
    with :ok <- validate(caption, place),
         {:ok, data} <-
           authorized(:patch, "/api/cli/photos/#{id}", json: %{caption: caption, place: place}),
         {:ok, %{id: ^id} = photo} <- decode(data) do
      {:ok, photo}
    else
      {:ok, _} -> {:error, :invalid}
      error -> error
    end
  end

  defp validate(caption, place) do
    cond do
      String.length(caption) > 1000 -> {:error, :caption}
      String.length(place) > 100 -> {:error, :place}
      true -> :ok
    end
  end

  def delete(id) when is_integer(id) do
    with {:ok, _} <- authorized(:delete, "/api/cli/photos/#{id}"), do: :ok
  end

  def upload(path, progress) do
    case File.stat(path) do
      {:ok, %{size: size}} when size > @limit ->
        {:error, :large}

      {:ok, %{type: :regular, size: size}} when size > 0 ->
        stream = upload_stream(path, size, progress)
        file = {stream, filename: "photo.jpg", content_type: "image/jpeg", size: size}

        with {:ok, data} <- authorized(:post, "/api/cli/photos", form_multipart: [file: file]),
             do: decode(data)

      _ ->
        {:error, :file}
    end
  end

  defp upload_stream(path, size, progress) do
    # Stream from the staged JPEG. Only report whole percentage changes.
    path
    |> File.stream!(256 * 1024)
    |> Stream.transform(0, fn chunk, sent ->
      total = sent + byte_size(chunk)
      percent = div(total * 100, size)
      if percent > div(sent * 100, size), do: progress.(percent)
      {[chunk], total}
    end)
  end

  defp authorized(method, path, opts \\ []) do
    case MobSecureStore.get(@account) do
      {:ok, ""} ->
        {:error, :expired}

      {:ok, token} ->
        case request(method, path, token, opts) do
          {:error, :expired} = error ->
            clear_session()
            error

          result ->
            result
        end

      _ ->
        {:error, :keychain}
    end
  end

  defp request(method, path, token \\ nil, opts \\ []) do
    request =
      Req.new(
        method: method,
        adapter: Application.get_env(:bnana, :photo_adapter, Req.Finch),
        url: @origin <> path,
        headers: [accept: "application/json"],
        redirect: false,
        retry: false,
        receive_timeout: 120_000,
        request_timeout: 180_000
      )

    request = if token, do: Req.merge(request, auth: {:bearer, token}), else: request

    case Req.request(request, opts) do
      {:ok, %{status: status, body: body}} when status in 200..299 -> {:ok, body}
      {:ok, %{status: 401}} -> {:error, if(token, do: :expired, else: :credentials)}
      {:ok, %{status: status}} -> {:error, {:http, status}}
      {:error, _} -> {:error, :network}
    end
  end

  defp decode(%{"id" => id, "width" => w, "height" => h, "taken_at" => date} = row)
       when is_integer(id) and id > 0 and is_integer(w) and is_integer(h) and is_binary(date) do
    caption = row["caption"] || ""
    place = row["place"] || ""

    if is_binary(caption) and is_binary(place) do
      {:ok, %{id: id, width: w, height: h, taken_at: date, caption: caption, place: place}}
    else
      {:error, :invalid}
    end
  end

  defp decode(_), do: {:error, :invalid}

  def message(:caption), do: "Keep the caption within 1,000 characters."
  def message(:place), do: "Keep the place within 100 characters."
  def message(:credentials), do: "Check your Phoenix email and password."
  def message(:expired), do: "Sign in again to manage photos."
  def message(:file), do: "Choose the photo again."
  def message(:large), do: "Each photo must be 30 MB or smaller."
  def message(:keychain), do: "Couldn’t access your Photos session in Keychain."
  def message(:revoke), do: "Signed out here. Couldn’t revoke the session on Phoenix."
  def message(:invalid), do: "Unexpected response from Phoenix."
  def message({:http, 404}), do: "This photo no longer exists. Refresh the gallery."
  def message({:http, 413}), do: message(:large)
  def message({:http, 422}), do: "Phoenix couldn’t process this photo or its details."
  def message({:http, status}), do: "Phoenix returned an error (#{status}). Try again."
  def message(_), do: "Couldn’t reach Phoenix. Check your connection and try again."
end
