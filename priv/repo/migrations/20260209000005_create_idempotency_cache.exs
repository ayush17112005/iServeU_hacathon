defmodule IsupayX.Repo.Migrations.CreateIdempotencyCache do
  use Ecto.Migration

  def change do
    create table(:idempotency_cache) do
      add :idempotency_key, :string, null: false
      add :request_hash, :string, null: false
      add :response_body, :text, null: false  # Cached JSON response
      add :status_code, :integer, null: false
      add :expires_at, :utc_datetime, null: false
      
      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:idempotency_cache, [:idempotency_key])
    create index(:idempotency_cache, [:expires_at])
  end
end
