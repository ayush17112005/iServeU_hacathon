defmodule IsupayXWeb.Router do
  use IsupayXWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/api/v1", IsupayXWeb do
    pipe_through :api

    post "/transactions", TransactionController, :create
  end
end
