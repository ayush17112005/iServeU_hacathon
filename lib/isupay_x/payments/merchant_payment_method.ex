defmodule IsupayX.Payments.MerchantPaymentMethod do
  @moduledoc """
  Join table between Merchant and PaymentMethod with additional attributes.
  This allows merchant-specific configuration for each payment method.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "merchant_payment_methods" do
    belongs_to :merchant, IsupayX.Payments.Merchant
    belongs_to :payment_method, IsupayX.Payments.PaymentMethod

    field :is_active, :boolean, default: true
    field :per_transaction_limit, :integer
    field :daily_limit, :integer
    field :monthly_limit, :integer
    field :custom_fees_percentage, :decimal
    field :custom_fees_fixed, :integer
    field :settlement_period_days, :integer

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(merchant_payment_method, attrs) do
    merchant_payment_method
    |> cast(attrs, [
      :merchant_id,
      :payment_method_id,
      :is_active,
      :per_transaction_limit,
      :daily_limit,
      :monthly_limit,
      :custom_fees_percentage,
      :custom_fees_fixed,
      :settlement_period_days
    ])
    |> validate_required([:merchant_id, :payment_method_id])
    |> foreign_key_constraint(:merchant_id)
    |> foreign_key_constraint(:payment_method_id)
    |> unique_constraint([:merchant_id, :payment_method_id])
  end
end
