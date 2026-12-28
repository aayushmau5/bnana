defmodule Bnana.Blogs do
  @moduledoc "Persistence API for local work-in-progress blog drafts."
  import Ecto.Query

  alias Bnana.{BlogDraft, Repo}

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

  @doc "Writes a Markdown copy in the cache for the system share sheet."
  def export_markdown(%BlogDraft{} = draft, cache) do
    path = Path.join(cache, "draft-#{draft.id}.md")
    title = String.trim(draft.title || "")
    heading = if title == "", do: "", else: "# #{title}\n\n"

    with :ok <- File.write(path, [heading, draft.body || ""]), do: {:ok, path}
  end

  def delete_draft(%BlogDraft{} = draft), do: Repo.delete(draft)
end
