defmodule IsupayX.ValidationTest do
  use IsupayX.DataCase
  
  alias IsupayX.Validation.{Pipeline, SchemaValidator, EntityValidator, BusinessRuleValidator}
  alias IsupayX.{Repo, Payments}
  alias IsupayX.Payments.{Merchant, PaymentMethod}

  describe "SchemaValidator" do
    test "validates required fields" do
      params = %{}
      
      {:error, error} = SchemaValidator.validate(params)
      
      assert error.http_status == 400
      assert error.error.layer == "schema"
      assert error.error.code == "SCHEMA_MISSING_FIELD"
      assert length(error.error.details) > 0
    end

    test "validates amount must be positive" do
      params = %{
        "amount" => -500.00,
        "currency" => "INR",
        "payment_method" => "upi",
        "reference_id" => "ORDER-001",
        "customer" => %{"email" => "test@example.com", "phone" => "+919876543210"}
      }
      
      {:error, error} = SchemaValidator.validate(params)
      
      assert error.http_status == 400
      assert error.error.code == "SCHEMA_INVALID_AMOUNT"
    end

    test "validates email format" do
      params = %{
        "amount" => 100.00,
        "currency" => "INR",
        "payment_method" => "upi",
        "reference_id" => "ORDER-001",
        "customer" => %{"email" => "invalid-email", "phone" => "+919876543210"}
      }
      
      {:error, error} = SchemaValidator.validate(params)
      
      assert error.http_status == 400
      assert Enum.any?(error.error.details, fn d -> d.field == "customer.email" end)
    end

    test "validates phone format" do
      params = %{
        "amount" => 100.00,
        "currency" => "INR",
        "payment_method" => "upi",
        "reference_id" => "ORDER-001",
        "customer" => %{"email" => "test@example.com", "phone" => "123456"}
      }
      
      {:error, error} = SchemaValidator.validate(params)
      
      assert error.http_status == 400
      assert Enum.any?(error.error.details, fn d -> d.field == "customer.phone" end)
    end

    test "passes valid params" do
      params = %{
        "amount" => 1500.00,
        "currency" => "INR",
        "payment_method" => "upi",
        "reference_id" => "ORDER-001",
        "customer" => %{"email" => "test@example.com", "phone" => "+919876543210"}
      }
      
      {:ok, validated} = SchemaValidator.validate(params)
      
      assert validated == params
    end
  end

  describe "EntityValidator" do
    setup do
      # Seed test data
      upi = Repo.insert!(%PaymentMethod{
        code: "upi",
        name: "UPI",
        min_amount: 100,
        max_amount: 20_000_000,
        is_active: true
      })

      merchant = Repo.insert!(%Merchant{
        name: "Test Merchant",
        email: "test@merchant.com",
        api_key: "test_key",
        onboarding_status: "activated",
        kyc_status: "approved",
        kyc_tier: "tier_2"
      })

      {:ok, merchant: merchant, upi: upi}
    end

    test "rejects inactive merchant", %{merchant: merchant} do
      inactive_merchant = %{merchant | onboarding_status: "review"}
      
      params = %{"payment_method" => "upi"}
      context = %{merchant: inactive_merchant}
      
      {:error, error} = EntityValidator.validate(params, context)
      
      assert error.http_status == 403
      assert error.error.code == "ENTITY_MERCHANT_INACTIVE"
    end

    test "rejects merchant without approved KYC", %{merchant: merchant} do
      pending_merchant = %{merchant | kyc_status: "pending"}
      
      params = %{"payment_method" => "upi"}
      context = %{merchant: pending_merchant}
      
      {:error, error} = EntityValidator.validate(params, context)
      
      assert error.http_status == 403
      assert error.error.code == "ENTITY_MERCHANT_KYC_INVALID"
    end

    test "accepts legacy 'verified' KYC status", %{merchant: merchant} do
      legacy_merchant = %{merchant | kyc_status: "verified"}
      
      # This should pass entity validation for KYC
      assert Merchant.kyc_approved?(legacy_merchant) == true
    end
  end
end
