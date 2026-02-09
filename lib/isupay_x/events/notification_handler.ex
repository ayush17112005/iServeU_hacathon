defmodule IsupayX.Events.NotificationHandler do
  @moduledoc """
  Event subscriber that listens to transaction events and simulates webhook notifications.
  Implements back-pressure and retry logic.
  """
  use GenServer
  require Logger

  @max_mailbox_size 100
  @critical_events ["transaction.authorized", "transaction.failed"]

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def init(_state) do
    # Subscribe to transaction events
    Phoenix.PubSub.subscribe(IsupayX.PubSub, "txn:*")
    
    {:ok, %{dropped_count: 0}}
  end

  @impl true
  def handle_info({:event, event}, state) do
    # Check mailbox size for back-pressure
    {:message_queue_len, queue_len} = Process.info(self(), :message_queue_len)
    
    if queue_len > @max_mailbox_size and event.event_type not in @critical_events do
      Logger.warning("Back-pressure triggered: dropping non-critical event #{event.event_type}")
      {:noreply, %{state | dropped_count: state.dropped_count + 1}}
    else
      handle_event_with_retry(event, 0)
      {:noreply, state}
    end
  end

  defp handle_event_with_retry(event, retry_count) do
    case handle_event(event) do
      :ok ->
        :ok
      
      {:error, reason} when retry_count < 3 ->
        # Exponential backoff: 1s, 5s, 30s
        delay = case retry_count do
          0 -> 1_000
          1 -> 5_000
          2 -> 30_000
        end
        
        Logger.warning("Event processing failed (attempt #{retry_count + 1}/3): #{inspect(reason)}")
        Process.sleep(delay)
        handle_event_with_retry(event, retry_count + 1)
      
      {:error, reason} ->
        # All retries exhausted - send to dead letter queue
        Logger.error("Event processing failed after 3 retries: #{inspect(reason)}")
        IsupayX.Events.DeadLetterQueue.add_event(event, reason, retry_count)
    end
  end

  defp handle_event(event) do
    try do
      # Simulate sending webhook notification
      Logger.info("""
      📤 Webhook Notification Simulated
      Event Type: #{event.event_type}
      Event ID: #{event.event_id}
      Merchant ID: #{get_in(event.data, ["merchant_id"])}
      Payload: #{Jason.encode!(event)}
      """)
      
      :ok
    rescue
      error ->
        {:error, Exception.message(error)}
    end
  end
end
