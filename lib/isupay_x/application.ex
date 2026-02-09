defmodule IsupayX.Application do
  @moduledoc """
  The IsupayX Application service and supervision tree.
  """

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      # Start the Ecto repository
      IsupayX.Repo,
      # Start the PubSub system
      {Phoenix.PubSub, name: IsupayX.PubSub},
      # Start the Endpoint (http/https)
      IsupayXWeb.Endpoint,
      # Start the distributed mutex lock store
      {IsupayX.Concurrency.LockStore, []},
      # Start the event notification handler
      IsupayX.Events.NotificationHandler,
      # Start the dead letter queue
      IsupayX.Events.DeadLetterQueue
    ]

    opts = [strategy: :one_for_one, name: IsupayX.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    IsupayXWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
