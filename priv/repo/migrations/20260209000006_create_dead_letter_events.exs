defmodule IsupayX.Repo.Migrations.CreateDeadLetterEvents do
  use Ecto.Migration

  def change do
    create table(:dead_letter_events) do
      add :event_id, :string, null: false
      add :event_type, :string, null: false
      add :event_data, :text, null: false  # JSON
      add :error_message, :text
      add :retry_count, :integer, null: false, default: 0
      add :last_retry_at, :utc_datetime
      add :failed_at, :utc_datetime, null: false
      
      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:dead_letter_events, [:event_id])
    create index(:dead_letter_events, [:event_type])
    create index(:dead_letter_events, [:failed_at])
  end
end
