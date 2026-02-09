defmodule IsupayX.Services.TransactionService do
  @moduledoc """
  Service for creating and managing transactions.
  Publishes events on state changes.
  """

  alias IsupayX.{Repo, Payments}
  alias IsupayX.Payments.Transaction
  alias IsupayX.Events.Publisher

  def create_transaction(validated_data, idempotency_key, conn) do
    merchant = validated_data[:merchant]
    payment_method = validated_data[:payment_method]
    compliance_flags = validated_data[:compliance_flags] || []
    
    # Build transaction attributes
    attrs = %{
      merchant_id: merchant.id,
      payment_method_id: payment_method.id,
      amount: validated_data[:amount_paise],
      currency: validated_data["currency"],
      reference_id: validated_data["reference_id"],
      customer_email: get_in(validated_data, ["customer", "email"]),
      customer_phone: get_in(validated_data, ["customer", "phone"]),
      customer_name: get_in(validated_data, ["customer", "name"]),
      idempotency_key: idempotency_key,
      idempotency_hash: if(idempotency_key, do: hash_request_params(validated_data), else: nil),
      status: "processing",
      compliance_flags: if(compliance_flags != [], do: Jason.encode!(compliance_flags), else: nil),
      is_flagged_for_review: "AMOUNT_REPORTING" in compliance_flags,
      ip_address: get_client_ip(conn),
      user_agent: get_user_agent(conn),
      metadata: Jason.encode!(%{
        payment_method_code: validated_data["payment_method"]
      })
    }
    
    case Payments.create_transaction(attrs) do
      {:ok, transaction} ->
        # Publish transaction created event
        Publisher.publish_transaction_event(transaction, "processing", %{
          merchant_id: merchant.id,
          amount: transaction.amount,
          currency: transaction.currency,
          payment_method: validated_data["payment_method"]
        })
        
        {:ok, transaction, compliance_flags}
      
      {:error, _changeset} = error ->
        error
    end
  end

  defp hash_request_params(validated_data) do
    # Extract only the original request params (not enriched data with structs)
    params = %{
      "amount" => validated_data["amount"],
      "currency" => validated_data["currency"],
      "payment_method" => validated_data["payment_method"],
      "reference_id" => validated_data["reference_id"],
      "customer" => validated_data["customer"]
    }
    
    params
    |> Jason.encode!()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  defp get_client_ip(conn) do
    case Plug.Conn.get_req_header(conn, "x-forwarded-for") do
      [ip | _] -> ip
      [] -> 
        case conn.remote_ip do
          {a, b, c, d} -> "#{a}.#{b}.#{c}.#{d}"
          _ -> "unknown"
        end
    end
  end

  defp get_user_agent(conn) do
    case Plug.Conn.get_req_header(conn, "user-agent") do
      [ua | _] -> ua
      [] -> "unknown"
    end
  end
end
