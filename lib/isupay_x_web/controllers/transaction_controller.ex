defmodule IsupayXWeb.TransactionController do
  use IsupayXWeb, :controller
  
  require Logger
  
  alias IsupayX.{Payments, Validation}
  alias IsupayX.Services.{IdempotencyService, TransactionService}

  @doc """
  POST /api/v1/transactions
  Creates a new transaction with full validation pipeline.
  """
  def create(conn, params) do
    # Extract headers
    api_key = get_req_header(conn, "x-api-key") |> List.first()
    idempotency_key = get_req_header(conn, "idempotency-key") |> List.first()
    request_id = Logger.metadata()[:request_id] || generate_request_id()
    
    # Check authentication
    with {:ok, merchant} <- authenticate_merchant(api_key),
         {:ok, response, status} <- handle_idempotency(idempotency_key, params, merchant) do
      # Check if we should create or return cached
      case response do
        :create ->
          # No cached response - proceed with transaction creation
          create_transaction(conn, params, merchant, idempotency_key, request_id)
        
        cached_response ->
          # Return cached response
          conn
          |> put_status(status)
          |> json(cached_response)
      end
    else
      {:error, :unauthorized} ->
        send_error_response(conn, 401, "AUTHENTICATION_FAILED", "Missing or invalid API key", "authentication", request_id)
      
      {:error, :conflict} ->
        send_error_response(conn, 409, "IDEMPOTENCY_CONFLICT", 
          "Idempotency key already used with different request body", "idempotency", request_id)
    end
  end

  defp authenticate_merchant(nil), do: {:error, :unauthorized}
  defp authenticate_merchant(api_key) do
    case Payments.get_merchant_by_api_key(api_key) do
      nil -> {:error, :unauthorized}
      merchant -> {:ok, merchant}
    end
  end

  defp handle_idempotency(nil, _params, _merchant), do: {:ok, :create, nil}
  defp handle_idempotency(idempotency_key, params, _merchant) do
    IdempotencyService.check_idempotency(idempotency_key, params)
  end

  defp create_transaction(conn, params, merchant, idempotency_key, request_id) do
    context = %{merchant: merchant, request_id: request_id}
    
    # Run validation pipeline
    case Validation.Pipeline.validate(params, context) do
      {:ok, validated_data} ->
        # Create transaction
        case TransactionService.create_transaction(validated_data, idempotency_key, conn) do
          {:ok, transaction, compliance_flags} ->
            response = build_success_response(transaction, compliance_flags, request_id)
            
            # Cache response if idempotency key provided
            if idempotency_key do
              IdempotencyService.cache_response(idempotency_key, params, response, 201)
            end
            
            conn
            |> put_status(201)
            |> json(response)
          
          {:error, reason} ->
            send_error_response(conn, 500, "TRANSACTION_CREATION_FAILED", 
              "Failed to create transaction: #{inspect(reason)}", "system", request_id)
        end
      
      {:error, error_response} ->
        # Validation failed - return structured error
        send_validation_error(conn, error_response, request_id)
    end
  end

  defp send_validation_error(conn, error_response, request_id) do
    response = Map.put(error_response, :metadata, %{
      request_id: request_id,
      timestamp: DateTime.utc_now() |> DateTime.to_iso8601(),
      version: "v1"
    })
    
    conn
    |> put_status(error_response.http_status)
    |> json(Map.delete(response, :http_status))
  end

  defp send_error_response(conn, status, code, message, layer, request_id) do
    response = %{
      success: false,
      error: %{
        code: code,
        message: message,
        layer: layer,
        details: []
      },
      metadata: %{
        request_id: request_id,
        timestamp: DateTime.utc_now() |> DateTime.to_iso8601(),
        version: "v1"
      }
    }
    
    conn
    |> put_status(status)
    |> json(response)
  end

  defp build_success_response(transaction, compliance_flags, request_id) do
    response = %{
      success: true,
      data: %{
        transaction_id: transaction.transaction_id,
        status: transaction.status,
        amount: transaction.amount / 100,  # Convert paise to rupees
        currency: transaction.currency,
        payment_method: transaction.payment_method_id,
        reference_id: transaction.reference_id,
        created_at: DateTime.to_iso8601(transaction.inserted_at)
      },
      metadata: %{
        request_id: request_id,
        timestamp: DateTime.utc_now() |> DateTime.to_iso8601(),
        version: "v1"
      }
    }
    
    # Add compliance flags if present
    if compliance_flags != [] do
      put_in(response, [:metadata, :compliance_flags], compliance_flags)
    else
      response
    end
  end

  defp generate_request_id do
    "req_" <> (:crypto.strong_rand_bytes(12) |> Base.encode16(case: :lower))
  end
end
