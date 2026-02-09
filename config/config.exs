import Config

config :isupay_x,
  ecto_repos: [IsupayX.Repo],
  generators: [timestamp_type: :utc_datetime]

# Configures the endpoint
config :isupay_x, IsupayXWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Phoenix.Endpoint.Cowboy2Adapter,
  render_errors: [
    formats: [json: IsupayXWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: IsupayX.PubSub,
  live_view: [signing_salt: "isupay_live_view_salt"]

# Configures Elixir's Logger
config :logger, :console,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config
import_config "#{config_env()}.exs"
