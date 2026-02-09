defmodule IsupayX.Repo.Migrations.CreatePaymentMethods do
  use Ecto.Migration

  def change do
    create table(:payment_methods) do
      add :code, :string, null: false
      add :name, :string, null: false
      add :description, :string
      
      # Payment method constraints
      # Amounts stored in smallest currency unit (paise for INR)
      add :min_amount, :integer, null: false, default: 0
      add :max_amount, :integer, null: false
      
      # Status
      add :is_active, :boolean, null: false, default: true
      
      # Metadata
      add :supported_currencies, :text  # JSON array
      add :processing_time, :string
      add :fees_percentage, :decimal, precision: 5, scale: 2
      add :fees_fixed, :integer
      
      timestamps(type: :utc_datetime)
    end

    create unique_index(:payment_methods, [:code])
    create index(:payment_methods, [:is_active])
  end
end
