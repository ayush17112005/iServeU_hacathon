defmodule IsupayX.Payments.PaymentMethod do
  use Ecto.Schema
  import Ecto.Changeset

  schema "payment_methods" do
    field :code, :string
    field :name, :string
    field :description, :string
    field :min_amount, :integer
    field :max_amount, :integer
    field :is_active, :boolean, default: true
    field :supported_currencies, :string
    field :processing_time, :string
    field :fees_percentage, :decimal
    field :fees_fixed, :integer

    has_many :transactions, IsupayX.Payments.Transaction
    has_many :merchant_payment_methods, IsupayX.Payments.MerchantPaymentMethod
    has_many :merchants, through: [:merchant_payment_methods, :merchant]

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(payment_method, attrs) do
    payment_method
    |> cast(attrs, [
      :code,
      :name,
      :description,
      :min_amount,
      :max_amount,
      :is_active,
      :supported_currencies,
      :processing_time,
      :fees_percentage,
      :fees_fixed
    ])
    |> validate_required([:code, :name, :min_amount, :max_amount])
    |> validate_number(:min_amount, greater_than_or_equal_to: 0)
    |> validate_number(:max_amount, greater_than: 0)
    |> unique_constraint(:code)
  end

  @doc """
  Parse supported currencies from JSON string.
  """
  def supported_currencies_list(%__MODULE__{supported_currencies: nil}), do: []
  def supported_currencies_list(%__MODULE__{supported_currencies: json}) do
    case Jason.decode(json) do
      {:ok, list} -> list
      _ -> []
    end
  end
end
