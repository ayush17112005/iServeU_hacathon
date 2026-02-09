defmodule IsupayX.Payments.IdempotencyCache do
  use Ecto.Schema
  import Ecto.Changeset

  schema "idempotency_cache" do
    field :idempotency_key, :string
    field :request_hash, :string
    field :response_body, :string
    field :status_code, :integer
    field :expires_at, :utc_datetime

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @doc false
  def changeset(cache, attrs) do
    cache
    |> cast(attrs, [:idempotency_key, :request_hash, :response_body, :status_code, :expires_at])
    |> validate_required([:idempotency_key, :request_hash, :response_body, :status_code, :expires_at])
    |> unique_constraint(:idempotency_key)
  end

  @doc """
  Generate hash of request params.
  """
  def hash_request(params) do
    params
    |> Jason.encode!()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  @doc """
  Check if cache entry is expired.
  """
  def expired?(%__MODULE__{expires_at: expires_at}) do
    DateTime.compare(DateTime.utc_now(), expires_at) == :gt
  end
end
