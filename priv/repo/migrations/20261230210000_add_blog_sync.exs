defmodule Bnana.Repo.Migrations.AddBlogSync do
  use Ecto.Migration

  def change do
    alter table(:blog_drafts) do
      add(:remote_id, :string)
      add(:sync_enabled, :boolean, null: false, default: false)
      add(:revision, :integer, null: false, default: 0)
      add(:base_title, :text)
      add(:base_body, :text)
      add(:conflict_copy, :boolean, null: false, default: false)
    end

    create(unique_index(:blog_drafts, [:remote_id]))
  end
end
