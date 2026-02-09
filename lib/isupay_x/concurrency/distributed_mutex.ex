defmodule IsupayX.Concurrency.DistributedMutex do
  @moduledoc """
  Distributed Mutex convenience wrapper around LockStore.
  
  Provides easy-to-use locking functions:
  - acquire/3
  - release/1
  - with_lock/4
  """

  alias IsupayX.Concurrency.LockStore

  @doc """
  Acquire a lock for a resource.
  
  Options:
  - ttl: Lock time-to-live in milliseconds (default: 30_000)
  - timeout: How long to wait for lock in milliseconds (default: 0, no wait)
  """
  defdelegate acquire(resource_type, resource_id, opts \\ []), to: LockStore

  @doc """
  Release a lock.
  Verifies the caller is the lock owner.
  """
  defdelegate release(lock_ref), to: LockStore

  @doc """
  Execute a function with a lock.
  Ensures lock is released even if function raises.
  
  Example:
      DistributedMutex.with_lock(:merchant_balance, merchant_id, [ttl: 30_000], fn ->
        # Critical section
        check_balance()
        update_balance()
      end)
  """
  defdelegate with_lock(resource_type, resource_id, opts \\ [], fun), to: LockStore
end
