defmodule IsupayX.Events.DeadLetterQueue do
  @moduledoc """
  Dead Letter Queue for events that failed processing after retries.
  Stores failed events in both ETS (fast access) and database (persistence).
  """
  use GenServer
  require Logger
  
  alias IsupayX.{Repo, Events.DeadLetterEvent}

  @table :dead_letter_queue

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def init(_state) do
    table = :ets.new(@table, [:set, :public, :named_table, read_concurrency: true])
    {:ok, %{table: table}}
  end

  @doc """
  Add a failed event to the dead letter queue.
  """
  def add_event(event, error_reason, retry_count) do
    GenServer.cast(__MODULE__, {:add_event, event, error_reason, retry_count})
  end

  @doc """
  List all dead letter events.
  """
  def list_dead_letters do
    @table
    |> :ets.tab2list()
    |> Enum.map(fn {_key, event_data} -> event_data end)
  end

  @impl true
  def handle_cast({:add_event, event, error_reason, retry_count}, state) do
    event_data = %{
      event_id: event.event_id,
      event_type: event.event_type,
      event_data: event,
      error_message: to_string(error_reason),
      retry_count: retry_count,
      failed_at: DateTime.utc_now()
    }

    # Store in ETS
    :ets.insert(@table, {event.event_id, event_data})

    # Persist to database
    %DeadLetterEvent{}
    |> DeadLetterEvent.changeset(%{
      event_id: event.event_id,
      event_type: event.event_type,
      event_data: Jason.encode!(event),
      error_message: to_string(error_reason),
      retry_count: retry_count,
      last_retry_at: DateTime.utc_now(),
      failed_at: DateTime.utc_now()
    })
    |> Repo.insert(on_conflict: :replace_all, conflict_target: :event_id)

    Logger.error("""
    💀 Event moved to Dead Letter Queue
    Event ID: #{event.event_id}
    Event Type: #{event.event_type}
    Error: #{error_reason}
    Retry Count: #{retry_count}
    """)

    {:noreply, state}
  end
end
