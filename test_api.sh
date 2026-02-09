#!/bin/bash

# Test Cases for iSupayX Transaction API
# Based on Question Paper Section C

BASE_URL="http://localhost:4000/api/v1"
MERCHANT_KEY="test_key_merchant_001"

echo "=========================================="
echo "iSupayX API Test Suite"
echo "=========================================="
echo ""

# Test Case C.TC1: Happy Path - Successful UPI Transaction
echo "TEST C.TC1: Happy Path - Successful UPI Transaction"
curl -X POST "$BASE_URL/transactions" \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: $MERCHANT_KEY" \
  -H "Idempotency-Key: idem_001" \
  -d '{
    "amount": 1500.00,
    "currency": "INR",
    "payment_method": "upi",
    "reference_id": "ORDER-001",
    "customer": {
      "email": "test@example.com",
      "phone": "+919876543210"
    }
  }' | jq .
echo -e "\nExpected: 201 Created with success: true, status: processing\n"
echo "=========================================="
echo ""

# Test Case C.TC2: Schema Validation Failure - Missing Amount
echo "TEST C.TC2: Schema Validation Failure - Missing Amount"
curl -X POST "$BASE_URL/transactions" \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: $MERCHANT_KEY" \
  -H "Idempotency-Key: idem_002" \
  -d '{
    "currency": "INR",
    "payment_method": "upi",
    "reference_id": "ORDER-002"
  }' | jq .
echo -e "\nExpected: 400 Bad Request, error.code: SCHEMA_MISSING_FIELD, error.layer: schema\n"
echo "=========================================="
echo ""

# Test Case C.TC3: Schema Validation - Negative Amount
echo "TEST C.TC3: Schema Validation - Negative Amount"
curl -X POST "$BASE_URL/transactions" \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: $MERCHANT_KEY" \
  -H "Idempotency-Key: idem_003" \
  -d '{
    "amount": -500.00,
    "currency": "INR",
    "payment_method": "upi",
    "reference_id": "ORDER-003",
    "customer": {
      "email": "test@example.com",
      "phone": "+919876543210"
    }
  }' | jq .
echo -e "\nExpected: 400, error.code: SCHEMA_INVALID_AMOUNT, error.layer: schema\n"
echo "=========================================="
echo ""

# Test Case C.TC4: Entity Validation - Inactive Merchant
echo "TEST C.TC4: Entity Validation - Inactive Merchant"
curl -X POST "$BASE_URL/transactions" \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: test_key_merchant_002_inactive" \
  -H "Idempotency-Key: idem_004" \
  -d '{
    "amount": 1500.00,
    "currency": "INR",
    "payment_method": "upi",
    "reference_id": "ORDER-004",
    "customer": {
      "email": "test@example.com",
      "phone": "+919876543210"
    }
  }' | jq .
echo -e "\nExpected: 403, error.code: ENTITY_MERCHANT_INACTIVE, error.layer: entity\n"
echo "=========================================="
echo ""

# Test Case C.TC5: Entity Validation - KYC Not Approved
echo "TEST C.TC5: Entity Validation - KYC Not Approved"
curl -X POST "$BASE_URL/transactions" \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: test_key_merchant_004_kyc_pending" \
  -H "Idempotency-Key: idem_005" \
  -d '{
    "amount": 1500.00,
    "currency": "INR",
    "payment_method": "upi",
    "reference_id": "ORDER-005",
    "customer": {
      "email": "test@example.com",
      "phone": "+919876543210"
    }
  }' | jq .
echo -e "\nExpected: 403, error.code: ENTITY_MERCHANT_KYC_INVALID, error.layer: entity\n"
echo "=========================================="
echo ""

# Test Case C.TC6: Business Rule - Amount Exceeds Payment Method Max
echo "TEST C.TC6: Business Rule - Amount Exceeds Payment Method Max"
curl -X POST "$BASE_URL/transactions" \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: $MERCHANT_KEY" \
  -H "Idempotency-Key: idem_006" \
  -d '{
    "amount": 250000.00,
    "currency": "INR",
    "payment_method": "upi",
    "reference_id": "ORDER-006",
    "customer": {
      "email": "test@example.com",
      "phone": "+919876543210"
    }
  }' | jq .
echo -e "\nExpected: 422, error.code: RULE_AMOUNT_ABOVE_MAX, error.layer: business_rule\n"
echo "=========================================="
echo ""

# Test Case C.TC7: Business Rule - Amount Below Minimum
echo "TEST C.TC7: Business Rule - Amount Below Minimum"
curl -X POST "$BASE_URL/transactions" \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: $MERCHANT_KEY" \
  -H "Idempotency-Key: idem_007" \
  -d '{
    "amount": 50.00,
    "currency": "INR",
    "payment_method": "credit_card",
    "reference_id": "ORDER-007",
    "customer": {
      "email": "test@example.com",
      "phone": "+919876543210"
    }
  }' | jq .
echo -e "\nExpected: 422, error.code: RULE_AMOUNT_BELOW_MIN, error.layer: business_rule\n"
echo "=========================================="
echo ""

# Test Case C.TC8: Compliance - Large Transaction Flagging
echo "TEST C.TC8: Compliance - Large Transaction Flagging"
curl -X POST "$BASE_URL/transactions" \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: $MERCHANT_KEY" \
  -H "Idempotency-Key: idem_008" \
  -d '{
    "amount": 250000.00,
    "currency": "INR",
    "payment_method": "netbanking",
    "reference_id": "ORDER-008",
    "customer": {
      "email": "test@example.com",
      "phone": "+919876543210"
    }
  }' | jq .
echo -e "\nExpected: 201 (succeeds but flagged), metadata.compliance_flags: [AMOUNT_REPORTING]\n"
echo "=========================================="
echo ""

# Test Case C.TC9a: Idempotency - Duplicate Request (same body)
echo "TEST C.TC9a: Idempotency - First Request"
curl -X POST "$BASE_URL/transactions" \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: $MERCHANT_KEY" \
  -H "Idempotency-Key: idem_009_duplicate" \
  -d '{
    "amount": 1000.00,
    "currency": "INR",
    "payment_method": "upi",
    "reference_id": "ORDER-009",
    "customer": {
      "email": "test@example.com",
      "phone": "+919876543210"
    }
  }' | jq .
echo -e "\nExpected: 201 Created\n"

echo "TEST C.TC9b: Idempotency - Second Request (same key, same body)"
curl -X POST "$BASE_URL/transactions" \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: $MERCHANT_KEY" \
  -H "Idempotency-Key: idem_009_duplicate" \
  -d '{
    "amount": 1000.00,
    "currency": "INR",
    "payment_method": "upi",
    "reference_id": "ORDER-009",
    "customer": {
      "email": "test@example.com",
      "phone": "+919876543210"
    }
  }' | jq .
echo -e "\nExpected: 200 OK (return cached response)\n"

echo "TEST C.TC9c: Idempotency - Conflict (same key, different body)"
curl -X POST "$BASE_URL/transactions" \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: $MERCHANT_KEY" \
  -H "Idempotency-Key: idem_009_duplicate" \
  -d '{
    "amount": 2000.00,
    "currency": "INR",
    "payment_method": "upi",
    "reference_id": "ORDER-009-DIFFERENT",
    "customer": {
      "email": "test@example.com",
      "phone": "+919876543210"
    }
  }' | jq .
echo -e "\nExpected: 409 Conflict\n"
echo "=========================================="
echo ""

# Test Case C.TC10: Authentication - Missing API Key
echo "TEST C.TC10: Authentication - Missing API Key"
curl -X POST "$BASE_URL/transactions" \
  -H "Content-Type: application/json" \
  -H "Idempotency-Key: idem_010" \
  -d '{
    "amount": 1500.00,
    "currency": "INR",
    "payment_method": "upi",
    "reference_id": "ORDER-010",
    "customer": {
      "email": "test@example.com",
      "phone": "+919876543210"
    }
  }' | jq .
echo -e "\nExpected: 401 Unauthorized\n"
echo "=========================================="
echo ""

echo "✅ All test cases completed!"
