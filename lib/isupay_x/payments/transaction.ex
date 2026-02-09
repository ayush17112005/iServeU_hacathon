defmodule IsupayX.Payments.Transaction do
  @moduledoc """
  Transaction schema with state machine support.
  
  State transitions:
  - pending -> processing (on creation)
  - processing -> authorized (payment gateway approved)
  - processing -> failed (payment gateway rejected)
  - authorized -> captured (funds captured)
  - authorized -> cancelled (merchant cancelled)
  - captured -> refunded (refund processed)
  """
  use Ecto.Schema
  import Ecto.Changeset

  @valid_states ~w(pending processing authorized captured failed cancelled refunded)
  @valid_transitions %{
    "pending" => ["processing", "failed"],
    "processing" => ["authorized", "failed"],
    "authorized" => ["captured", "cancelled"],
    "captured" => ["refunded"],
    "failed" => [],
    "cancelled" => [],
    "refunded" => []
  }

  schema "transactions" do
    field :transaction_id, :string
    field :amount, :integer
    field :currency, :string
    field :reference_id, :string
    field :status, :string
    field :customer_email, :string
    field :customer_phone, :string
    field :customer_name, :string
    field :idempotency_key, :string
    field :idempotency_hash, :string
    field :compliance_flags, :string
    field :risk_score, :integer
    field :is_flagged_for_review, :boolean, default: false
    field :gateway_transaction_id, :string
    field :gateway_response, :string
    field :failure_reason, :string
    field :failure_code, :string
    field :metadata, :string
    field :ip_address, :string
    field :user_agent, :string
    field :authorized_at, :utc_datetime
    field :captured_at, :utc_datetime
    field :failed_at, :utc_datetime
    field :refunded_at, :utc_datetime

    belongs_to :merchant, IsupayX.Payments.Merchant
    belongs_to :payment_method, IsupayX.Payments.PaymentMethod

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(transaction, attrs) do
    transaction
    |> cast(attrs, [
      :transaction_id,
      :merchant_id,
      :payment_method_id,
      :amount,
      :currency,
      :reference_id,
      :status,
      :customer_email,
      :customer_phone,
      :customer_name,
      :idempotency_key,
      :idempotency_hash,
      :compliance_flags,
      :risk_score,
      :is_flagged_for_review,
      :gateway_transaction_id,
      :gateway_response,
      :failure_reason,
      :failure_code,
      :metadata,
      :ip_address,
      :user_agent
    ])
    |> validate_required([:transaction_id, :merchant_id, :payment_method_id, :amount, :currency])
    |> validate_number(:amount, greater_than: 0)
    |> validate_inclusion(:status, @valid_states)
    |> validate_inclusion(:currency, ["INR", "USD"])
    |> unique_constraint(:transaction_id)
    |> unique_constraint(:idempotency_key)
    |> foreign_key_constraint(:merchant_id)
    |> foreign_key_constraint(:payment_method_id)
  end

  @doc """
  Validates if a state transition is allowed.
  """
  def valid_transition?(from_state, to_state) do
    to_state in Map.get(@valid_transitions, from_state, [])
  end

  @doc """
  Transition to a new state with validation.
  """
  def transition(transaction, new_state) do
    if valid_transition?(transaction.status, new_state) do
      timestamp_field = case new_state do
        "authorized" -> :authorized_at
        "captured" -> :captured_at
        "failed" -> :failed_at
        "refunded" -> :refunded_at
        _ -> nil
      end

      attrs = %{status: new_state}
      attrs = if timestamp_field, do: Map.put(attrs, timestamp_field, DateTime.utc_now()), else: attrs

      transaction
      |> change(attrs)
      |> validate_required([:status])
    else
      transaction
      |> change()
      |> add_error(:status, "invalid transition from #{transaction.status} to #{new_state}")
    end
  end

  @doc """
  Parse compliance flags from JSON string.
  """
  def compliance_flags_list(%__MODULE__{compliance_flags: nil}), do: []
  def compliance_flags_list(%__MODULE__{compliance_flags: json}) do
    case Jason.decode(json) do
      {:ok, list} -> list
      _ -> []
    end
  end

  @doc """
  Generate a unique transaction ID.
  """
  def generate_transaction_id do
    "txn_" <> :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)
  end
end
