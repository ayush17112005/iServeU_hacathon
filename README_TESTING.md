# iSupayX Payment Gateway - API Testing Guide

## Quick Start

### 1. Start the Server
```bash
mix phx.server
```

Server will start on `http://localhost:4000`

### 2. Run All Test Cases
```bash
chmod +x test_api.sh
./test_api.sh
```

Or use PowerShell on Windows:
```powershell
# See test_api.ps1 for PowerShell version
```

## Manual Testing

### Test Case 1: Successful Transaction
```bash
curl -X POST http://localhost:4000/api/v1/transactions \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: test_key_merchant_001" \
  -H "Idempotency-Key: test-001" \
  -d '{
    "amount": 1500.00,
    "currency": "INR",
    "payment_method": "upi",
    "reference_id": "ORDER-001",
    "customer": {
      "email": "customer@example.com",
      "phone": "+919876543210"
    }
  }'
```

**Expected Response** (201 Created):
```json
{
  "success": true,
  "data": {
    "transaction_id": "txn_...",
    "status": "processing",
    "amount": 1500.00,
    "currency": "INR",
    "payment_method": 1,
    "reference_id": "ORDER-001",
    "created_at": "2026-02-09T..."
  },
  "metadata": {
    "request_id": "req_...",
    "timestamp": "2026-02-09T...",
    "version": "v1"
  }
}
```

### Test Case 2: Missing Amount (Schema Validation)
```bash
curl -X POST http://localhost:4000/api/v1/transactions \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: test_key_merchant_001" \
  -H "Idempotency-Key: test-002" \
  -d '{
    "currency": "INR",
    "payment_method": "upi",
    "reference_id": "ORDER-002"
  }'
```

**Expected Response** (400 Bad Request):
```json
{
  "success": false,
  "error": {
    "code": "SCHEMA_MISSING_FIELD",
    "message": "Required field 'amount' is missing",
    "layer": "schema",
    "details": [
      {"field": "amount", "rule": "required", "message": "is required"}
    ]
  },
  "metadata": {
    "request_id": "req_...",
    "timestamp": "2026-02-09T...",
    "version": "v1"
  }
}
```

### Test Case 3: Compliance Flagging (Large Amount)
```bash
curl -X POST http://localhost:4000/api/v1/transactions \
  -H "Content-Type: application/json" \
  -H "X-Api-Key: test_key_merchant_001" \
  -H "Idempotency-Key: test-003" \
  -d '{
    "amount": 250000.00,
    "currency": "INR",
    "payment_method": "netbanking",
    "reference_id": "ORDER-003",
    "customer": {
      "email": "customer@example.com",
      "phone": "+919876543210"
    }
  }'
```

**Expected Response** (201 Created with compliance flags):
```json
{
  "success": true,
  "data": { ... },
  "metadata": {
    "request_id": "req_...",
    "timestamp": "2026-02-09T...",
    "version": "v1",
    "compliance_flags": ["AMOUNT_REPORTING"]
  }
}
```

## Test Merchants Available

| API Key | Status | KYC Status | Notes |
|---------|--------|------------|-------|
| `test_key_merchant_001` | activated | approved | ✅ Valid merchant |
| `test_key_merchant_002_inactive` | review | pending | ❌ Not activated |
| `test_key_merchant_003_legacy` | activated | verified (legacy) | ✅ Legacy KYC |
| `test_key_merchant_004_kyc_pending` | activated | not_started | ❌ KYC not approved |

## Payment Methods & Limits

| Method | Min Amount (INR) | Max Amount (INR) |
|--------|------------------|------------------|
| UPI | ₹1.00 | ₹200,000 |
| Credit Card | ₹100.00 | ₹5,000,000 |
| Debit Card | ₹1.00 | ₹2,000,000 |
| Net Banking | ₹1.00 | ₹10,000,000 |

## Error Response Format

All errors follow this structure:

```json
{
  "success": false,
  "error": {
    "code": "ERROR_CODE",
    "message": "Human readable message",
    "layer": "schema|entity|business_rule|risk|authentication",
    "details": [
      {
        "field": "field_name",
        "rule": "validation_rule",
        "message": "field specific message"
      }
    ]
  },
  "metadata": {
    "request_id": "req_...",
    "timestamp": "ISO-8601 timestamp",
    "version": "v1"
  }
}
```

## HTTP Status Codes

| Status | Layer | Meaning |
|--------|-------|---------|
| 200 | - | Idempotency cache hit |
| 201 | - | Transaction created |
| 400 | Schema | Validation error |
| 401 | Auth | Missing/invalid API key |
| 403 | Entity | Merchant inactive or KYC invalid |
| 409 | Idempotency | Same key, different body |
| 422 | Business Rule | Amount limits violated |
| 429 | Risk | Rate limit exceeded |
| 500 | System | Internal error |

## Viewing Events

Events are logged to console when transactions are created. You'll see:

```
[info] Published event: transaction.processing [evt_...]
📤 Webhook Notification Simulated
Event Type: transaction.processing
Event ID: evt_...
Merchant ID: 1
Payload: {...}
```

## Database Queries

View created transactions:
```bash
sqlite3 isupay_x_dev.db "SELECT transaction_id, status, amount, merchant_id FROM transactions;"
```

View idempotency cache:
```bash
sqlite3 isupay_x_dev.db "SELECT idempotency_key, status_code FROM idempotency_cache;"
```

## Troubleshooting

### Issue: Server not starting
```bash
# Check if port 4000 is already in use
lsof -i :4000   # Mac/Linux
netstat -ano | findstr :4000   # Windows

# Kill the process and restart
```

### Issue: Database locked
```bash
# Stop all connections
mix ecto.reset
mix run priv/repo/seeds.exs
```

### Issue: Validation not working as expected
Check the validation pipeline order in logs - it should stop at first failure.

## Performance Testing

Test velocity limiting (10+ transactions in 5 minutes):
```bash
for i in {1..15}; do
  curl -X POST http://localhost:4000/api/v1/transactions \
    -H "Content-Type: application/json" \
    -H "X-Api-Key: test_key_merchant_001" \
    -H "Idempotency-Key: velocity-test-$i" \
    -d '{"amount": 100, "currency": "INR", "payment_method": "upi", "reference_id": "VEL-'$i'", "customer": {"email": "test@example.com", "phone": "+919876543210"}}'
  echo ""
done
```

After 10 transactions in 5 minutes, you should get 429 error.
