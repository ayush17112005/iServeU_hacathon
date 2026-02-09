defmodule IsupayX.Events.Publisher do
  @moduledoc """
  Event publisher for domain events using Phoenix.PubSub.
  
  Publishes events with standard envelope:
  - event_id
  - event_type
  - version
  - timestamp
  - source
  - correlation_id
  - data
  - metadata
  
  Supports hierarchical topics: transaction.authorized, transaction.failed, etc.
  """

  require Logger

  @event_version "1.0"
  @event_source "isupay_x"

  def publish_transaction_event(transaction, event_type, additional_data \\ %{}) do
    event = build_event_envelope(
      "transaction.#{event_type}",
      Map.merge(%{
        transaction_id: transaction.transaction_id,
        merchant_id: transaction.merchant_id,
        status: transaction.status
      }, additional_data),
      %{
        correlation_id: transaction.transaction_id
      }
    )
    
    # Publish to hierarchical topics
    # - "txn:transaction:#{event_type}:#{merchant_id}" - specific
    # - "txn:*" - all events
    topics = [
      "txn:transaction:#{event_type}:#{transaction.merchant_id}",
      "txn:*"
    ]
    
    Enum.each(topics, fn topic ->
      Phoenix.PubSub.broadcast(
        IsupayX.PubSub,
        topic,
        {:event, event}
      )
    end)
    
    Logger.info("Published event: #{event.event_type} [#{event.event_id}]")
    
    :ok
  end

  defp build_event_envelope(event_type, data, metadata \\ %{}) do
    %{
      event_id: generate_event_id(),
      event_type: event_type,
      version: @event_version,
      timestamp: DateTime.utc_now() |> DateTime.to_iso8601(),
      source: @event_source,
      correlation_id: metadata[:correlation_id],
      data: data,
      metadata: metadata
    }
  end

  defp generate_event_id do
    "evt_" <> (:crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower))
  end
end
