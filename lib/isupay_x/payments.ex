defmodule IsupayX.Payments do
  @moduledoc """
  The Payments context - business logic for payment processing.
  """

  import Ecto.Query, warn: false
  alias IsupayX.Repo
  alias IsupayX.Payments.{Merchant, PaymentMethod, MerchantPaymentMethod, Transaction}

  ## Merchant functions

  @doc """
  Gets a merchant by API key.
  """
  def get_merchant_by_api_key(api_key) do
    Repo.get_by(Merchant, api_key: api_key)
  end

  @doc """
  Gets a merchant by API key with preloaded associations.
  """
  def get_merchant_by_api_key!(api_key) do
    Repo.get_by!(Merchant, api_key: api_key)
    |> Repo.preload(:merchant_payment_methods)
  end

  ## Payment Method functions

  @doc """
  Gets a payment method by code.
  """
  def get_payment_method_by_code(code) do
    Repo.get_by(PaymentMethod, code: code)
  end

  @doc """
  Gets active payment method by code.
  """
  def get_active_payment_method(code) do
    Repo.get_by(PaymentMethod, code: code, is_active: true)
  end

  ## Merchant Payment Method functions

  @doc """
  Gets the association between a merchant and payment method.
  """
  def get_merchant_payment_method(merchant_id, payment_method_id) do
    Repo.get_by(MerchantPaymentMethod, 
      merchant_id: merchant_id, 
      payment_method_id: payment_method_id
    )
  end

  @doc """
  Checks if a merchant has an active payment method enabled.
  """
  def merchant_has_payment_method?(merchant_id, payment_method_id) do
    query = from mpm in MerchantPaymentMethod,
      where: mpm.merchant_id == ^merchant_id,
      where: mpm.payment_method_id == ^payment_method_id,
      where: mpm.is_active == true

    Repo.exists?(query)
  end

  ## Transaction functions

  @doc """
  Creates a new transaction.
  """
  def create_transaction(attrs \\ %{}) do
    attrs = Map.put(attrs, :transaction_id, Transaction.generate_transaction_id())

    %Transaction{}
    |> Transaction.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Gets a transaction by ID.
  """
  def get_transaction(id) do
    Repo.get(Transaction, id)
  end

  @doc """
  Gets a transaction by transaction_id.
  """
  def get_transaction_by_transaction_id(transaction_id) do
    Repo.get_by(Transaction, transaction_id: transaction_id)
  end

  @doc """
  Updates a transaction.
  """
  def update_transaction(%Transaction{} = transaction, attrs) do
    transaction
    |> Transaction.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Transitions a transaction to a new state.
  """
  def transition_transaction(%Transaction{} = transaction, new_state) do
    transaction
    |> Transaction.transition(new_state)
    |> Repo.update()
  end

  @doc """
  Count transactions for a merchant in a time window (for velocity checks).
  """
  def count_recent_transactions(merchant_id, minutes_ago) do
    cutoff = DateTime.utc_now() |> DateTime.add(-minutes_ago * 60, :second)

    query = from t in Transaction,
      where: t.merchant_id == ^merchant_id,
      where: t.inserted_at >= ^cutoff

    Repo.aggregate(query, :count)
  end
end
