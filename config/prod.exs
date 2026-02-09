import Config

# For production, don't forget to configure the url host
# to something meaningful, Phoenix uses this information
# when generating URLs.

config :isupay_x, IsupayX.Repo,
  database: Path.expand("../isupay_x_prod.db", Path.dirname(__ENV__.file)),
  pool_size: 5

config :isupay_x, IsupayXWeb.Endpoint,
  url: [host: "example.com", port: 80],
  cache_static_manifest: "priv/static/cache_manifest.json"

# Do not print debug messages in production
config :logger, level: :info
