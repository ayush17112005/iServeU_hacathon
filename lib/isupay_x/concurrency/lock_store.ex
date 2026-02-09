defmodule IsupayX.Concurrency.LockStore do
  @moduledoc """
  ETS-backed lock store for distributed mutex implementation.
  Stores locks with TTL for automatic expiration.
  """
  use GenServer

  @table :lock_store

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def init(_state) do
    table = :ets.new(@table, [:set, :public, :named_table, read_concurrency: true])
    {:ok, %{table: table}}
  end

  @doc """
  Acquire a lock for a resource.
  Returns {:ok, lock_ref} or {:error, :lock_held}.
  """
  def acquire(resource_type, resource_id, opts \\ []) do
    key = {resource_type, resource_id}
    ttl = Keyword.get(opts, :ttl, 30_000)  # Default 30 seconds
    timeout = Keyword.get(opts, :timeout, 0)  # Default no wait
    
    acquire_with_retry(key, ttl, timeout, DateTime.utc_now())
  end

  defp acquire_with_retry(key, ttl, timeout, start_time) do
    lock_ref = make_ref()
    owner = self()
    expires_at = DateTime.utc_now() |> DateTime.add(ttl, :millisecond)
    
    # Try to insert lock - fails if key already exists
    case :ets.insert_new(@table, {key, lock_ref, owner, expires_at}) do
      true ->
        {:ok, lock_ref}
      
      false ->
        # Lock held - check if expired
        case :ets.lookup(@table, key) do
          [{^key, _ref, _owner, exp}] ->
            if DateTime.compare(DateTime.utc_now(), exp) == :gt do
              # Lock expired - delete and retry
              :ets.delete(@table, key)
              acquire_with_retry(key, ttl, timeout, start_time)
            else
              # Check if timeout exceeded
              elapsed = DateTime.diff(DateTime.utc_now(), start_time, :millisecond)
              if elapsed >= timeout do
                {:error, :lock_held}
              else
                # Wait and retry
                Process.sleep(10)
                acquire_with_retry(key, ttl, timeout, start_time)
              end
            end
          
          [] ->
            # Lock was released, retry
            acquire_with_retry(key, ttl, timeout, start_time)
        end
    end
  end

  @doc """
  Release a lock.
  Verifies the caller is the lock owner before releasing.
  """
  def release(lock_ref) do
    case find_lock_by_ref(lock_ref) do
      {key, ^lock_ref, owner, _expires_at} when owner == self() ->
        :ets.delete(@table, key)
        :ok
      
      {_key, ^lock_ref, _owner, _expires_at} ->
        {:error, :not_owner}
      
      nil ->
        {:error, :not_found}
    end
  end

  @doc """
  Execute a function with a lock.
  Ensures lock is released even if function raises.
  """
  def with_lock(resource_type, resource_id, opts \\ [], fun) do
    case acquire(resource_type, resource_id, opts) do
      {:ok, lock_ref} ->
        try do
          fun.()
        after
          release(lock_ref)
        end
      
      {:error, _} = error ->
        error
    end
  end

  defp find_lock_by_ref(lock_ref) do
    @table
    |> :ets.tab2list()
    |> Enum.find(fn {_key, ref, _owner, _expires} -> ref == lock_ref end)
  end

  @doc """
  Clean up expired locks (for housekeeping).
  """
  def cleanup_expired do
    now = DateTime.utc_now()
    
    @table
    |> :ets.tab2list()
    |> Enum.each(fn {key, _ref, _owner, expires_at} ->
      if DateTime.compare(now, expires_at) == :gt do
        :ets.delete(@table, key)
      end
    end)
    
    :ok
  end
end
