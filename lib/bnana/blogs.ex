defmodule Bnana.Blogs do
  @moduledoc "Persistence API for local work-in-progress blog drafts."
  import Ecto.Query

  alias Bnana.{BlogDraft, Repo}
  alias Bnana.Blogs.{Merge, Sync}

  def list_drafts do
    Repo.all(from(draft in BlogDraft, order_by: [desc: draft.updated_at, desc: draft.id]))
  end

  def get_draft!(id), do: Repo.get!(BlogDraft, id)

  def create_draft(attrs \\ %{}) do
    %BlogDraft{}
    |> BlogDraft.changeset(attrs)
    |> Repo.insert()
  end

  def update_draft(%BlogDraft{} = draft, attrs) do
    draft
    |> BlogDraft.changeset(attrs)
    |> Repo.update()
  end

  def linked, do: Repo.all(from(d in BlogDraft, where: d.sync_enabled))
  def by_remote(id), do: Repo.get_by(BlogDraft, remote_id: id)

  def set_sync(id, enabled) do
    draft = get_draft!(id)

    draft
    |> Ecto.Changeset.change(
      sync_enabled: enabled,
      remote_id: draft.remote_id || Ecto.UUID.generate(),
      conflict_copy: false
    )
    |> Repo.update()
    |> notify(:refresh)
  end

  def pending?(draft) do
    draft.sync_enabled and
      (draft.revision == 0 or draft.title != draft.base_title or draft.body != draft.base_body)
  end

  def status(%{conflict_copy: true}), do: "Local conflict copy"
  def status(%{sync_enabled: false}), do: "Draft"
  def status(draft), do: if(pending?(draft), do: "Sync pending", else: "Synced")

  def snapshot(%{"id" => id, "revision" => rev, "title" => title, "body" => body})
      when is_binary(id) and is_integer(rev) and rev > 0 and is_binary(title) and is_binary(body) do
    %{remote_id: id, revision: rev, title: title, body: body}
  end

  def snapshot(_), do: nil

  def import_remote(snapshot) do
    snapshot |> insert_remote() |> notify(:refresh)
  end

  defp insert_remote(snapshot) do
    text = Map.take(snapshot, [:title, :body, :remote_id])

    %BlogDraft{}
    |> Ecto.Changeset.change(Map.merge(text, baseline(snapshot)))
    |> Ecto.Changeset.unique_constraint(:remote_id)
    |> Repo.insert()
  end

  # Re-read inside the SQLite transaction. A network reply can cross an
  # autosave, and the screen can still be showing a previous revision.
  def save_editor(base, edited) do
    Repo.transact(fn ->
      current = get_draft!(edited.id)
      view = Map.take(edited, [:editor_mode, :cursor_position])

      local = Map.merge(Map.take(edited, [:title, :body]), view)

      if current.sync_enabled do
        case Merge.content(base, edited, current) do
          {:ok, text} -> update_draft(current, Map.merge(text, view))
          :conflict -> split(current, local, current)
        end
      else
        update_draft(current, local)
      end
    end)
    |> notify(:local)
  end

  def reconcile(remote, acknowledged) do
    Repo.transact(fn ->
      case by_remote(remote.remote_id) do
        %{sync_enabled: true, revision: rev} = local when rev < remote.revision ->
          base = acknowledged || %{title: local.base_title || "", body: local.base_body || ""}

          case Merge.content(base, local, remote) do
            {:ok, text} ->
              local |> Ecto.Changeset.change(Map.merge(text, baseline(remote))) |> Repo.update()

            :conflict ->
              split(local, %{}, remote)
          end

        _ ->
          {:ok, nil}
      end
    end)
  end

  # Keep the open editor on the writer's own words. Only the new row follows
  # Phoenix, so typing during conflict recovery can never overwrite its copy.
  defp split(local, edits, remote) do
    detached = %{
      sync_enabled: false,
      remote_id: nil,
      revision: 0,
      base_title: nil,
      base_body: nil,
      conflict_copy: true
    }

    with {:ok, copy} <-
           local |> Ecto.Changeset.change(Map.merge(detached, edits)) |> Repo.update(),
         {:ok, _} <- insert_remote(remote) do
      {:ok, copy}
    end
  end

  defp baseline(remote) do
    %{
      sync_enabled: true,
      revision: remote.revision,
      base_title: remote.title,
      base_body: remote.body
    }
  end

  defp notify({:ok, draft} = result, reason) do
    if draft.sync_enabled or draft.conflict_copy or reason == :refresh,
      do: Sync.changed(draft, reason)

    result
  end

  defp notify(error, _), do: error

  @doc "Writes a Markdown copy in the cache for the system share sheet."
  def export_markdown(%BlogDraft{} = draft, cache) do
    path = Path.join(cache, "draft-#{draft.id}.md")
    title = String.trim(draft.title || "")
    heading = if title == "", do: "", else: "# #{title}\n\n"

    with :ok <- File.write(path, [heading, draft.body || ""]), do: {:ok, path}
  end

  def delete_draft(%BlogDraft{} = draft), do: Repo.delete(draft)
end
