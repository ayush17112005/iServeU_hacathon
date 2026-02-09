defmodule IsupayX.Repo.Migrations.CreateTransactions do
  use Ecto.Migration

  def change do
    create table(:transactions) do
      add :transaction_id, :string, null: false
      add :merchant_id, references(:merchants, on_delete: :nothing), null: false
      add :payment_method_id, references(:payment_methods, on_delete: :nothing), null: false
      
      # Transaction details
      add :amount, :integer, null: false  # Stored in smallest unit (paise)
      add :currency, :string, null: false, default: "INR"
      add :reference_id, :string  # Merchant's reference
      
      # State machine
      # States: "pending" | "processing" | "authorized" | "captured" | "failed" | "cancelled" | "refunded"
      add :status, :string, null: false, default: "pending"
      
      # Customer details
      add :customer_email, :string
      add :customer_phone, :string
      add :customer_name, :string
      
      # Idempotency
      add :idempotency_key, :string
      add :idempotency_hash, :string  # Hash of request body for conflict detection
      
      # Compliance and risk flags
      add :compliance_flags, :text  # JSON array: ["AMOUNT_REPORTING", "HIGH_RISK_COUNTRY"]
      add :risk_score, :integer
      add :is_flagged_for_review, :boolean, default: false
      
      # Payment gateway response
      add :gateway_transaction_id, :string
      add :gateway_response, :text  # JSON
      add :failure_reason, :string
      add :failure_code, :string
      
      # Metadata
      add :metadata, :text  # JSON for additional data
      add :ip_address, :string
      add :user_agent, :string
      
      # Timestamps for state transitions
      add :authorized_at, :utc_datetime
      add :captured_at, :utc_datetime
      add :failed_at, :utc_datetime
      add :refunded_at, :utc_datetime
      
      timestamps(type: :utc_datetime)
    end

    create unique_index(:transactions, [:transaction_id])
    create unique_index(:transactions, [:idempotency_key], where: "idempotency_key IS NOT NULL")
    create index(:transactions, [:merchant_id])
    create index(:transactions, [:payment_method_id])
    create index(:transactions, [:status])
    create index(:transactions, [:reference_id])
    create index(:transactions, [:customer_email])
    create index(:transactions, [:is_flagged_for_review])
    create index(:transactions, [:inserted_at])  # For velocity checks
  end
end
