defmodule IsupayX.Repo do
  use Ecto.Repo,
    otp_app: :isupay_x,
    adapter: Ecto.Adapters.SQLite3
end
