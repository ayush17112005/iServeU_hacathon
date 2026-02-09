#!/bin/bash

# Colors for output
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

BASE_URL="http://localhost:4000/api/v1/transactions"
PASSED=0
FAILED=0

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}  iSupayX Payment Gateway - Test Suite${NC}"
echo -e "${BLUE}========================================${NC}"
echo ""

# Clean up old transactions to avoid velocity limit errors
echo -e "${YELLOW}Cleaning up old test data...${NC}"
cd "$(dirname "$0")"
mix run -e "
  alias IsupayX.Repo
  alias IsupayX.Payments.Transaction
  
  # Delete transactions older than 6 minutes or all test transactions
  Repo.delete_all(Transaction)
  IO.puts \"✓ Cleared old transactions\"
" 2>/dev/null
echo ""

# Helper function to extract status code
get_status() {
    echo "$1" | grep "HTTP" | awk '{print $2}'
}

# Helper function to check if response contains expected text
check_response() {
    local response="$1"
    local expected="$2"
    if echo "$response" | grep -q "$expected"; then
        return 0
    else
        return 1
    fi
}

# Test counter
TEST_NUM=0

run_test() {
    TEST_NUM=$((TEST_NUM + 1))
    local test_name="$1"
    local expected_status="$2"
    local expected_code="$3"
    shift 3
    
    echo -e "${YELLOW}TC${TEST_NUM}: ${test_name}${NC}"
    
    # Run curl and capture both headers and body
    response=$(curl -s -w "\nHTTP_STATUS:%{http_code}" "$@")
    
    # Extract status code
    status=$(echo "$response" | grep "HTTP_STATUS" | cut -d':' -f2)
    body=$(echo "$response" | sed '$d')
    
    # Check status code
    if [ "$status" = "$expected_status" ]; then
        # If we expect an error code, check for it
        if [ -n "$expected_code" ]; then
            if echo "$body" | grep -q "\"code\":\"$expected_code\""; then
                echo -e "  ${GREEN}✓ PASS${NC} - Status: $status, Code: $expected_code"
                PASSED=$((PASSED + 1))
            else
                echo -e "  ${RED}✗ FAIL${NC} - Status correct ($status) but expected code '$expected_code' not found"
                echo -e "  Response: $body"
                FAILED=$((FAILED + 1))
            fi
        else
            # Success case - check for success field
            if echo "$body" | grep -q '"success":true'; then
                echo -e "  ${GREEN}✓ PASS${NC} - Status: $status, Transaction created successfully"
                PASSED=$((PASSED + 1))
            else
                echo -e "  ${RED}✗ FAIL${NC} - Status correct ($status) but response malformed"
                echo -e "  Response: $body"
                FAILED=$((FAILED + 1))
            fi
        fi
    else
        echo -e "  ${RED}✗ FAIL${NC} - Expected status $expected_status, got $status"
        echo -e "  Response: $body"
        FAILED=$((FAILED + 1))
    fi
    echo ""
}

# TC1: Happy Path - UPI Transaction
run_test \
    "Happy Path - UPI Transaction" \
    "201" \
    "" \
    -X POST "$BASE_URL" \
    -H "Content-Type: application/json" \
    -H "X-Api-Key: test_key_merchant_001" \
    -H "Idempotency-Key: test-tc1-$(date +%s)" \
    -d '{
        "amount": 1500.00,
        "currency": "INR",
        "payment_method": "upi",
        "reference_id": "ORDER-TC1",
        "customer": {
            "email": "test@example.com",
            "phone": "+919876543210"
        }
    }'

# TC2: Missing Required Field (amount)
run_test \
    "Missing Required Field (amount)" \
    "400" \
    "SCHEMA_MISSING_FIELD" \
    -X POST "$BASE_URL" \
    -H "Content-Type: application/json" \
    -H "X-Api-Key: test_key_merchant_001" \
    -H "Idempotency-Key: test-tc2-$(date +%s)" \
    -d '{
        "currency": "INR",
        "payment_method": "upi",
        "reference_id": "ORDER-TC2"
    }'

# TC3: Negative Amount
run_test \
    "Negative Amount Validation" \
    "400" \
    "SCHEMA_INVALID_AMOUNT" \
    -X POST "$BASE_URL" \
    -H "Content-Type: application/json" \
    -H "X-Api-Key: test_key_merchant_001" \
    -H "Idempotency-Key: test-tc3-$(date +%s)" \
    -d '{
        "amount": -500.00,
        "currency": "INR",
        "payment_method": "upi",
        "reference_id": "ORDER-TC3",
        "customer": {
            "email": "test@example.com",
            "phone": "+919876543210"
        }
    }'

# TC4: Inactive Merchant
run_test \
    "Inactive Merchant Rejection" \
    "403" \
    "ENTITY_MERCHANT_INACTIVE" \
    -X POST "$BASE_URL" \
    -H "Content-Type: application/json" \
    -H "X-Api-Key: test_key_merchant_002_inactive" \
    -H "Idempotency-Key: test-tc4-$(date +%s)" \
    -d '{
        "amount": 1500.00,
        "currency": "INR",
        "payment_method": "upi",
        "reference_id": "ORDER-TC4",
        "customer": {
            "email": "test@example.com",
            "phone": "+919876543210"
        }
    }'

# TC5: KYC Not Approved
run_test \
    "KYC Not Approved Rejection" \
    "403" \
    "ENTITY_MERCHANT_KYC_INVALID" \
    -X POST "$BASE_URL" \
    -H "Content-Type: application/json" \
    -H "X-Api-Key: test_key_merchant_004_kyc_pending" \
    -H "Idempotency-Key: test-tc5-$(date +%s)" \
    -d '{
        "amount": 1500.00,
        "currency": "INR",
        "payment_method": "upi",
        "reference_id": "ORDER-TC5",
        "customer": {
            "email": "test@example.com",
            "phone": "+919876543210"
        }
    }'

# TC6: Amount Exceeds Payment Method Max (UPI max is 200,000 INR)
run_test \
    "Amount Exceeds Payment Method Max" \
    "422" \
    "RULE_AMOUNT_ABOVE_MAX" \
    -X POST "$BASE_URL" \
    -H "Content-Type: application/json" \
    -H "X-Api-Key: test_key_merchant_001" \
    -H "Idempotency-Key: test-tc6-$(date +%s)" \
    -d '{
        "amount": 250000.00,
        "currency": "INR",
        "payment_method": "upi",
        "reference_id": "ORDER-TC6",
        "customer": {
            "email": "test@example.com",
            "phone": "+919876543210"
        }
    }'

# TC7: Amount Below Payment Method Min (Credit card min is 100 INR)
run_test \
    "Amount Below Payment Method Min" \
    "422" \
    "RULE_AMOUNT_BELOW_MIN" \
    -X POST "$BASE_URL" \
    -H "Content-Type: application/json" \
    -H "X-Api-Key: test_key_merchant_001" \
    -H "Idempotency-Key: test-tc7-$(date +%s)" \
    -d '{
        "amount": 50.00,
        "currency": "INR",
        "payment_method": "credit_card",
        "reference_id": "ORDER-TC7",
        "customer": {
            "email": "test@example.com",
            "phone": "+919876543210"
        }
    }'

# TC8: Large Transaction with Compliance Flag (> 200,000 INR)
run_test \
    "Large Transaction Compliance Flagging" \
    "201" \
    "" \
    -X POST "$BASE_URL" \
    -H "Content-Type: application/json" \
    -H "X-Api-Key: test_key_merchant_001" \
    -H "Idempotency-Key: test-tc8-$(date +%s)" \
    -d '{
        "amount": 250000.00,
        "currency": "INR",
        "payment_method": "netbanking",
        "reference_id": "ORDER-TC8",
        "customer": {
            "email": "test@example.com",
            "phone": "+919876543210"
        }
    }'

# TC9a: Idempotency - Same Key, Same Body (should return cached)
IDEM_KEY="test-tc9-idempotency-$(date +%s)"
run_test \
    "Idempotency - First Request" \
    "201" \
    "" \
    -X POST "$BASE_URL" \
    -H "Content-Type: application/json" \
    -H "X-Api-Key: test_key_merchant_001" \
    -H "Idempotency-Key: $IDEM_KEY" \
    -d '{
        "amount": 5000.00,
        "currency": "INR",
        "payment_method": "credit_card",
        "reference_id": "ORDER-TC9",
        "customer": {
            "email": "test@example.com",
            "phone": "+919876543210"
        }
    }'

# TC9b: Same key, same body - should return 200 with cached response
run_test \
    "Idempotency - Cached Response (Same Body)" \
    "201" \
    "" \
    -X POST "$BASE_URL" \
    -H "Content-Type: application/json" \
    -H "X-Api-Key: test_key_merchant_001" \
    -H "Idempotency-Key: $IDEM_KEY" \
    -d '{
        "amount": 5000.00,
        "currency": "INR",
        "payment_method": "credit_card",
        "reference_id": "ORDER-TC9",
        "customer": {
            "email": "test@example.com",
            "phone": "+919876543210"
        }
    }'

# TC9c: Same key, different body - should return 409 conflict
run_test \
    "Idempotency - Conflict (Different Body)" \
    "409" \
    "IDEMPOTENCY_CONFLICT" \
    -X POST "$BASE_URL" \
    -H "Content-Type: application/json" \
    -H "X-Api-Key: test_key_merchant_001" \
    -H "Idempotency-Key: $IDEM_KEY" \
    -d '{
        "amount": 6000.00,
        "currency": "INR",
        "payment_method": "credit_card",
        "reference_id": "ORDER-TC9",
        "customer": {
            "email": "test@example.com",
            "phone": "+919876543210"
        }
    }'

# TC10: Missing API Key
run_test \
    "Missing API Key Authentication" \
    "401" \
    "AUTHENTICATION_FAILED" \
    -X POST "$BASE_URL" \
    -H "Content-Type: application/json" \
    -H "Idempotency-Key: test-tc10-$(date +%s)" \
    -d '{
        "amount": 1500.00,
        "currency": "INR",
        "payment_method": "upi",
        "reference_id": "ORDER-TC10",
        "customer": {
            "email": "test@example.com",
            "phone": "+919876543210"
        }
    }'

# Summary
echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}           Test Summary${NC}"
echo -e "${BLUE}========================================${NC}"
echo -e "Total Tests:  $TEST_NUM"
echo -e "${GREEN}Passed:       $PASSED${NC}"
if [ $FAILED -gt 0 ]; then
    echo -e "${RED}Failed:       $FAILED${NC}"
else
    echo -e "Failed:       $FAILED"
fi
echo -e "${BLUE}========================================${NC}"

if [ $FAILED -eq 0 ]; then
    echo -e "${GREEN}✓ All tests passed!${NC}"
    exit 0
else
    echo -e "${RED}✗ Some tests failed${NC}"
    exit 1
fi
