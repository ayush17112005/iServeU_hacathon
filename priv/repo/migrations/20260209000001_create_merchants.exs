defmodule IsupayX.Repo.Migrations.CreateMerchants do
  use Ecto.Migration

  def change do
    create table(:merchants) do
      add :name, :string, null: false
      add :email, :string, null: false
      add :phone, :string
      add :api_key, :string, null: false
      
      # Merchant status fields
      # onboarding_status: "review" | "activated" | "suspended" | "rejected"
      add :onboarding_status, :string, null: false, default: "review"
      
      # KYC status - supports both legacy and new values
      # Legacy: "pending" | "verified" | "rejected"
      # New: "not_started" | "in_progress" | "approved" | "rejected"
      # Decision: Accept both "verified" (legacy) and "approved" (new) as valid
      add :kyc_status, :string, null: false, default: "not_started"
      
      # KYC tier for transaction limits
      # "tier_1" | "tier_2" | "tier_3"
      add :kyc_tier, :string, null: false, default: "tier_1"
      
      # Webhook configuration
      add :webhook_url, :string
      add :webhook_secret, :string
      
      # Business details
      add :business_name, :string
      add :business_type, :string
      add :gst_number, :string
      
      timestamps(type: :utc_datetime)
    end

    create unique_index(:merchants, [:email])
    create unique_index(:merchants, [:api_key])
    create index(:merchants, [:onboarding_status])
    create index(:merchants, [:kyc_status])
  end
end
