defmodule IsupayX.Services.IdempotencyService do
  @moduledoc """
  Handles idempotency for transaction creation.
  
  - Same key + same body -> return cached response
  - Same key + different body -> return conflict error
  - No cached response -> proceed with creation
  """

  alias IsupayX.Repo
  alias IsupayX.Payments.IdempotencyCache
  import Ecto.Query

  # Cache expires after 24 hours
  @cache_ttl_hours 24

  def check_idempotency(idempotency_key, params) do
    request_hash = IdempotencyCache.hash_request(params)
    
    case get_cached_response(idempotency_key) do
      nil ->
        {:ok, :create, nil}
      
      %IdempotencyCache{request_hash: ^request_hash, response_body: body, status_code: status} ->
        # Same request - return cached response
        {:ok, Jason.decode!(body), status}
      
      %IdempotencyCache{} ->
        # Different request with same key - conflict
        {:error, :conflict}
    end
  end

  def cache_response(idempotency_key, params, response, status_code) do
    request_hash = IdempotencyCache.hash_request(params)
    expires_at = DateTime.utc_now() |> DateTime.add(@cache_ttl_hours * 3600, :second)
    
    %IdempotencyCache{}
    |> IdempotencyCache.changeset(%{
      idempotency_key: idempotency_key,
      request_hash: request_hash,
      response_body: Jason.encode!(response),
      status_code: status_code,
      expires_at: expires_at
    })
    |> Repo.insert(on_conflict: :replace_all, conflict_target: :idempotency_key)
  end

  defp get_cached_response(idempotency_key) do
    now = DateTime.utc_now()
    
    query = from c in IdempotencyCache,
      where: c.idempotency_key == ^idempotency_key,
      where: c.expires_at > ^now
    
    Repo.one(query)
  end
end
