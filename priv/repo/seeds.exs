# Script for populating the database. You can run it as:
#
#     mix run priv/repo/seeds.exs
#

alias IsupayX.Repo
alias IsupayX.Payments.{Merchant, PaymentMethod, MerchantPaymentMethod}

# Clean existing data
Repo.delete_all(MerchantPaymentMethod)
Repo.delete_all(Merchant)
Repo.delete_all(PaymentMethod)

# Create payment methods
# Based on spec: UPI max 200,000 INR, Credit card min 100 INR
upi = Repo.insert!(%PaymentMethod{
  code: "upi",
  name: "UPI",
  description: "Unified Payments Interface",
  min_amount: 100,  # 1.00 INR in paise
  max_amount: 20_000_000,  # 200,000 INR in paise
  is_active: true,
  supported_currencies: Jason.encode!(["INR"]),
  processing_time: "instant",
  fees_percentage: Decimal.new("1.5"),
  fees_fixed: 0
})

credit_card = Repo.insert!(%PaymentMethod{
  code: "credit_card",
  name: "Credit Card",
  description: "Credit Card Payment",
  min_amount: 10_000,  # 100.00 INR in paise (from spec)
  max_amount: 500_000_000,  # 5,000,000 INR in paise
  is_active: true,
  supported_currencies: Jason.encode!(["INR", "USD"]),
  processing_time: "2-3 business days",
  fees_percentage: Decimal.new("2.0"),
  fees_fixed: 300
})

debit_card = Repo.insert!(%PaymentMethod{
  code: "debit_card",
  name: "Debit Card",
  description: "Debit Card Payment",
  min_amount: 100,  # 1.00 INR in paise
  max_amount: 200_000_000,  # 2,000,000 INR in paise
  is_active: true,
  supported_currencies: Jason.encode!(["INR"]),
  processing_time: "1-2 business days",
  fees_percentage: Decimal.new("1.8"),
  fees_fixed: 200
})

netbanking = Repo.insert!(%PaymentMethod{
  code: "netbanking",
  name: "Net Banking",
  description: "Net Banking Payment",
  min_amount: 100,  # 1.00 INR in paise
  max_amount: 1_000_000_000,  # 10,000,000 INR in paise
  is_active: true,
  supported_currencies: Jason.encode!(["INR"]),
  processing_time: "1 business day",
  fees_percentage: Decimal.new("1.2"),
  fees_fixed: 500
})

# Create test merchants
merchant_001 = Repo.insert!(%Merchant{
  name: "Test Merchant 001",
  email: "merchant001@example.com",
  phone: "+919876543210",
  api_key: "test_key_merchant_001",
  onboarding_status: "activated",
  kyc_status: "approved",  # New system value
  kyc_tier: "tier_2",
  webhook_url: "https://merchant001.example.com/webhook",
  webhook_secret: "webhook_secret_001",
  business_name: "Test Business 001",
  business_type: "ecommerce"
})

merchant_002 = Repo.insert!(%Merchant{
  name: "Test Merchant 002 - Inactive",
  email: "merchant002@example.com",
  phone: "+919876543211",
  api_key: "test_key_merchant_002_inactive",
  onboarding_status: "review",  # Not activated - for testing entity validation
  kyc_status: "pending",
  kyc_tier: "tier_1",
  business_name: "Test Business 002"
})

merchant_003 = Repo.insert!(%Merchant{
  name: "Test Merchant 003 - Legacy KYC",
  email: "merchant003@example.com",
  phone: "+919876543212",
  api_key: "test_key_merchant_003_legacy",
  onboarding_status: "activated",
  kyc_status: "verified",  # Legacy value - should be accepted
  kyc_tier: "tier_3",
  webhook_url: "https://merchant003.example.com/webhook",
  business_name: "Test Business 003"
})

merchant_004 = Repo.insert!(%Merchant{
  name: "Test Merchant 004 - KYC Pending",
  email: "merchant004@example.com",
  phone: "+919876543213",
  api_key: "test_key_merchant_004_kyc_pending",
  onboarding_status: "activated",
  kyc_status: "not_started",  # KYC not approved - for testing
  kyc_tier: "tier_1",
  business_name: "Test Business 004"
})

# Associate payment methods with merchants
Repo.insert!(%MerchantPaymentMethod{
  merchant_id: merchant_001.id,
  payment_method_id: upi.id,
  is_active: true,
  per_transaction_limit: 50_000_000  # 500,000 INR
})

Repo.insert!(%MerchantPaymentMethod{
  merchant_id: merchant_001.id,
  payment_method_id: credit_card.id,
  is_active: true,
  per_transaction_limit: 100_000_000  # 1,000,000 INR
})

Repo.insert!(%MerchantPaymentMethod{
  merchant_id: merchant_001.id,
  payment_method_id: debit_card.id,
  is_active: true
})

Repo.insert!(%MerchantPaymentMethod{
  merchant_id: merchant_001.id,
  payment_method_id: netbanking.id,
  is_active: true
})

Repo.insert!(%MerchantPaymentMethod{
  merchant_id: merchant_003.id,
  payment_method_id: upi.id,
  is_active: true
})

Repo.insert!(%MerchantPaymentMethod{
  merchant_id: merchant_003.id,
  payment_method_id: credit_card.id,
  is_active: true
})

IO.puts("✅ Database seeded successfully!")
IO.puts("Created #{Repo.aggregate(PaymentMethod, :count)} payment methods")
IO.puts("Created #{Repo.aggregate(Merchant, :count)} merchants")
IO.puts("Created #{Repo.aggregate(MerchantPaymentMethod, :count)} merchant-payment method associations")
