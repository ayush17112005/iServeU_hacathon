defmodule IsupayX.Repo.Migrations.CreateMerchantPaymentMethods do
  use Ecto.Migration

  def change do
    create table(:merchant_payment_methods) do
      add :merchant_id, references(:merchants, on_delete: :delete_all), null: false
      add :payment_method_id, references(:payment_methods, on_delete: :delete_all), null: false
      
      # Join table with additional attributes
      # This allows merchant-specific configuration for each payment method
      add :is_active, :boolean, null: false, default: true
      add :per_transaction_limit, :integer  # Override default limit for this merchant
      add :daily_limit, :integer
      add :monthly_limit, :integer
      
      # Custom fees for this merchant-method combination
      add :custom_fees_percentage, :decimal, precision: 5, scale: 2
      add :custom_fees_fixed, :integer
      
      # Settlement configuration
      add :settlement_period_days, :integer, default: 2
      
      timestamps(type: :utc_datetime)
    end

    create unique_index(:merchant_payment_methods, [:merchant_id, :payment_method_id])
    create index(:merchant_payment_methods, [:merchant_id])
    create index(:merchant_payment_methods, [:payment_method_id])
    create index(:merchant_payment_methods, [:is_active])
  end
end
