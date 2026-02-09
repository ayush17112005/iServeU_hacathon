defmodule IsupayX.Events.DeadLetterEvent do
  use Ecto.Schema
  import Ecto.Changeset

  schema "dead_letter_events" do
    field :event_id, :string
    field :event_type, :string
    field :event_data, :string
    field :error_message, :string
    field :retry_count, :integer, default: 0
    field :last_retry_at, :utc_datetime
    field :failed_at, :utc_datetime

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @doc false
  def changeset(event, attrs) do
    event
    |> cast(attrs, [:event_id, :event_type, :event_data, :error_message, :retry_count, :last_retry_at, :failed_at])
    |> validate_required([:event_id, :event_type, :event_data, :failed_at])
    |> unique_constraint(:event_id)
  end
end
