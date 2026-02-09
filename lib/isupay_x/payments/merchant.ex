defmodule IsupayX.Payments.Merchant do
  use Ecto.Schema
  import Ecto.Changeset

  schema "merchants" do
    field :name, :string
    field :email, :string
    field :phone, :string
    field :api_key, :string
    field :onboarding_status, :string
    field :kyc_status, :string
    field :kyc_tier, :string
    field :webhook_url, :string
    field :webhook_secret, :string
    field :business_name, :string
    field :business_type, :string
    field :gst_number, :string

    has_many :transactions, IsupayX.Payments.Transaction
    has_many :merchant_payment_methods, IsupayX.Payments.MerchantPaymentMethod
    has_many :payment_methods, through: [:merchant_payment_methods, :payment_method]

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(merchant, attrs) do
    merchant
    |> cast(attrs, [
      :name,
      :email,
      :phone,
      :api_key,
      :onboarding_status,
      :kyc_status,
      :kyc_tier,
      :webhook_url,
      :webhook_secret,
      :business_name,
      :business_type,
      :gst_number
    ])
    |> validate_required([:name, :email, :api_key])
    |> validate_format(:email, ~r/^[^\s]+@[^\s]+$/, message: "must be a valid email")
    |> validate_inclusion(:onboarding_status, ["review", "activated", "suspended", "rejected"])
    |> validate_inclusion(:kyc_status, ["not_started", "pending", "in_progress", "approved", "verified", "rejected"])
    |> validate_inclusion(:kyc_tier, ["tier_1", "tier_2", "tier_3"])
    |> unique_constraint(:email)
    |> unique_constraint(:api_key)
  end

  @doc """
  Checks if merchant is active and can process transactions.
  """
  def active?(%__MODULE__{onboarding_status: "activated"}), do: true
  def active?(_), do: false

  @doc """
  Checks if merchant KYC is approved.
  Accepts both legacy "verified" and new "approved" status.
  """
  def kyc_approved?(%__MODULE__{kyc_status: status}) when status in ["approved", "verified"], do: true
  def kyc_approved?(_), do: false

  @doc """
  Returns per-transaction limit based on KYC tier (in paise).
  """
  def transaction_limit(%__MODULE__{kyc_tier: "tier_1"}), do: 10_000_000  # 100,000 INR
  def transaction_limit(%__MODULE__{kyc_tier: "tier_2"}), do: 50_000_000  # 500,000 INR
  def transaction_limit(%__MODULE__{kyc_tier: "tier_3"}), do: 200_000_000  # 2,000,000 INR
  def transaction_limit(_), do: 10_000_000  # Default to tier_1
end
