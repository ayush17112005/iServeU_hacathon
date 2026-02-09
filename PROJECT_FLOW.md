# 🔄 iSupayX Project Flow - Complete Journey

**From Payment Request to Database to Webhook - Everything Explained**

---

## 🎯 The Big Picture (30 Second Overview)

```
Customer wants to pay ₹1500
    ↓
Merchant's app sends request to our API
    ↓
We check: Is merchant valid? Is amount correct? Too many requests?
    ↓
If ALL checks pass → Save transaction → Send webhook → Return success
If ANY check fails → Return error immediately
```

**That's it!** Now let's see the details step-by-step...

---

## 📋 Complete Flow (Step-by-Step)

### **STEP 0: Before the Request** (Setup)

**What happened before**:
```
1. Merchant signed up → Got API key "test_key_merchant_001"
2. Database seeded with:
   - 4 merchants
   - 4 payment methods (UPI, cards, netbanking)
   - Associations (which merchant can use which payment method)
3. Server started: mix phx.server
4. Listening on: http://localhost:4000
```

---

### **STEP 1: Customer Clicks "Pay Now"** 

**What happens on merchant's website**:
```javascript
// Frontend (merchant's website/app)
fetch('https://our-gateway.com/api/v1/transactions', {
  method: 'POST',
  headers: {
    'Content-Type': 'application/json',
    'X-Api-Key': 'test_key_merchant_001',        // ← Who is making request
    'Idempotency-Key': 'order-12345-payment-1'   // ← Prevent duplicates
  },
  body: JSON.stringify({
    amount: 1500.00,
    currency: 'INR',
    payment_method: 'upi',
    reference_id: 'ORDER-12345',
    customer: {
      email: 'customer@example.com',
      phone: '+919876543210'
    }
  })
})
```

**HTTP Request looks like**:
```http
POST /api/v1/transactions HTTP/1.1
Host: localhost:4000
Content-Type: application/json
X-Api-Key: test_key_merchant_001
Idempotency-Key: order-12345-payment-1

{
  "amount": 1500.00,
  "currency": "INR",
  "payment_method": "upi",
  "reference_id": "ORDER-12345",
  "customer": {
    "email": "customer@example.com",
    "phone": "+919876543210"
  }
}
```

---

### **STEP 2: Request Arrives at Phoenix Server**

**What happens**:
```
HTTP Request
    ↓
Phoenix Endpoint (endpoint.ex)
    ↓
Plug Pipeline (parses JSON, adds logging, etc.)
    ↓
Router (router.ex)
```

**In router.ex**:
```elixir
# File: lib/isupay_x_web/router.ex

post "/transactions", TransactionController, :create
# ↑ Routes to TransactionController.create() function
```

**Translation**: "Send this to the transaction controller"

---

### **STEP 3: Controller Receives Request**

**File**: `lib/isupay_x_web/controllers/transaction_controller.ex`

```elixir
def create(conn, params) do
  # Extract headers
  api_key = get_req_header(conn, "x-api-key") |> List.first()
  # → "test_key_merchant_001"
  
  idempotency_key = get_req_header(conn, "idempotency-key") |> List.first()
  # → "order-12345-payment-1"
  
  # Generate unique request ID for logging
  request_id = "req_abc123..."
  
  # Now start processing...
```

---

### **STEP 4: Authentication (Check Merchant)**

```elixir
# Still in transaction_controller.ex

with {:ok, merchant} <- authenticate_merchant(api_key)
```

**What happens**:
```
1. Query database: SELECT * FROM merchants WHERE api_key = 'test_key_merchant_001'

2. Found merchant:
   %Merchant{
     id: 1,
     name: "Test Merchant 001",
     api_key: "test_key_merchant_001",
     onboarding_status: "activated",
     kyc_status: "approved",
     kyc_tier: "tier_2"
   }

3. Return: {:ok, merchant}
```

**If API key is wrong**:
```
1. Query returns: nil
2. Return: {:error, :unauthorized}
3. Jump to error handling → Return 401 Unauthorized
4. STOP HERE (no validation, no transaction created)
```

**✅ Success**: Merchant found, continue to next step

---

### **STEP 5: Idempotency Check (Duplicate Prevention)**

```elixir
{:ok, response, status} <- handle_idempotency(idempotency_key, params, merchant)
```

**What happens**:
```
1. Calculate hash of request body:
   hash("amount=1500, currency=INR, payment_method=upi, ...")
   → "343f07e3b84f2ae994525adc3d25b60e..."

2. Query database:
   SELECT * FROM idempotency_cache 
   WHERE idempotency_key = 'order-12345-payment-1'
   AND expires_at > NOW()

3. Three possible outcomes:
```

**Scenario A: First Time (New Request)**
```
Query returns: nil (no cached response)
Return: {:ok, :create, nil}
→ Continue to validation
```

**Scenario B: Duplicate (Exact Same Request)**
```
Query returns:
  idempotency_key: "order-12345-payment-1"
  request_hash: "343f07e3b84f2ae994525adc3d25b60e..." ← MATCHES!
  response_body: '{"success": true, "data": {...}}'
  status_code: 201

Return: {:ok, cached_response, 201}
→ Skip validation, return cached response immediately
→ NO NEW TRANSACTION CREATED
```

**Scenario C: Conflict (Same Key, Different Body)**
```
Query returns:
  idempotency_key: "order-12345-payment-1"
  request_hash: "999aaabbb..." ← DOESN'T MATCH!

Return: {:error, :conflict}
→ Return 409 Conflict error
→ STOP HERE
```

**✅ Success** (Scenario A): New request, continue to validation

---

### **STEP 6: Validation Pipeline (The Main Event!)**

**File**: `lib/isupay_x/validation/pipeline.ex`

```elixir
case Pipeline.validate(params, context) do
  {:ok, validated_data} -> # All layers passed!
  {:error, error_response} -> # Some layer failed
end
```

**The pipeline runs 5 validators in sequence**:

---

#### **Layer 1: Schema Validator** (0.5ms)

**File**: `lib/isupay_x/validation/schema_validator.ex`

**Question**: Is the data formatted correctly?

```
Checks:
✓ Is "amount" field present? → YES (1500.00)
✓ Is "amount" a number? → YES
✓ Is "amount" positive? → YES (> 0)
✓ Is "currency" present? → YES ("INR")
✓ Is "payment_method" present? → YES ("upi")
✓ Is "customer" present? → YES
✓ Is "customer.email" valid format? → YES (has @ and .)
✓ Is "customer.phone" valid format? → YES (starts with +91)

Result: {:ok, params} → Continue to Layer 2
```

**If ANY check fails** (example: amount = -500):
```
Error:
{
  "error": {
    "code": "SCHEMA_INVALID_AMOUNT",
    "message": "Amount must be greater than 0",
    "layer": "schema",
    "details": [...]
  }
}

HTTP Status: 400 Bad Request
STOP HERE → Return error to client
```

**✅ Success**: All schema checks passed, continue...

---

#### **Layer 2: Entity Validator** (2-3ms)

**File**: `lib/isupay_x/validation/entity_validator.ex`

**Question**: Do these entities exist and are they valid?

```
Check 1: Is merchant active?
  Query: merchant.onboarding_status
  Result: "activated" ✓

Check 2: Is merchant KYC approved?
  Query: merchant.kyc_status
  Result: "approved" ✓ (also accepts "verified" for legacy)

Check 3: Does payment method exist?
  Query: SELECT * FROM payment_methods WHERE code = 'upi' AND is_active = true
  Result: %PaymentMethod{id: 1, code: "upi", max_amount: 20000000} ✓

Check 4: Can this merchant use this payment method?
  Query: SELECT * FROM merchant_payment_methods 
         WHERE merchant_id = 1 AND payment_method_id = 1 AND is_active = true
  Result: Found association ✓

Result: {:ok, enriched_params} → Continue to Layer 3
```

**Enriched params now include**:
```elixir
%{
  "amount" => 1500.00,
  "currency" => "INR",
  "payment_method" => "upi",
  ...
  merchant: %Merchant{id: 1, ...},           # ← Added by validator
  payment_method: %PaymentMethod{id: 1, ...} # ← Added by validator
}
```

**If ANY check fails** (example: merchant inactive):
```
Error:
{
  "error": {
    "code": "ENTITY_MERCHANT_INACTIVE",
    "message": "Merchant is not active (status: review)",
    "layer": "entity"
  }
}

HTTP Status: 403 Forbidden
STOP HERE → Return error to client
```

**✅ Success**: Merchant is active, KYC approved, payment method enabled, continue...

---

#### **Layer 3: Business Rule Validator** (1-2ms)

**File**: `lib/isupay_x/validation/business_rule_validator.ex`

**Question**: Are amount limits respected?

```
Convert amount to paise:
  ₹1500.00 → 150,000 paise

Check 1: Payment method min/max
  UPI min: 100 paise (₹1.00)
  UPI max: 20,000,000 paise (₹200,000)
  Our amount: 150,000 paise (₹1,500)
  Result: Within limits ✓

Check 2: Merchant per-transaction limit
  Query: SELECT per_transaction_limit FROM merchant_payment_methods
         WHERE merchant_id = 1 AND payment_method_id = 1
  Result: 50,000,000 paise (₹500,000)
  Our amount: 150,000 paise
  Result: Within limit ✓

Check 3: KYC tier limit
  Merchant KYC tier: "tier_2"
  Tier 2 limit: 50,000,000 paise (₹500,000)
  Our amount: 150,000 paise
  Result: Within limit ✓

Result: {:ok, params} → Continue to Layer 4
```

**If ANY check fails** (example: amount = ₹250,000 via UPI):
```
Error:
{
  "error": {
    "code": "RULE_AMOUNT_ABOVE_MAX",
    "message": "Amount exceeds maximum limit for upi (max: ₹200,000)",
    "layer": "business_rule"
  }
}

HTTP Status: 422 Unprocessable Entity
STOP HERE → Return error to client
```

**✅ Success**: All amount limits respected, continue...

---

#### **Layer 4: Compliance Validator** (0.1ms)

**File**: `lib/isupay_x/validation/compliance_validator.ex`

**Question**: Should we flag this for regulatory reporting?

```
Convert amount to paise:
  ₹1,500 → 150,000 paise

Check: Is amount > ₹200,000?
  Threshold: 20,000,000 paise
  Our amount: 150,000 paise
  Result: NO, below threshold

Flags: [] (empty)

Result: {:ok, params_with_flags} → Continue to Layer 5
```

**If amount was ₹250,000**:
```
Check: Is amount > ₹200,000?
  Our amount: 25,000,000 paise
  Result: YES, exceeds threshold

Flags: ["AMOUNT_REPORTING"]

Result: {:ok, params_with_flags} → Continue to Layer 5
(Transaction still proceeds! Compliance never blocks)
```

**✅ Success**: No flags needed for ₹1,500, continue...

---

#### **Layer 5: Risk Validator** (1-2ms)

**File**: `lib/isupay_x/validation/risk_validator.ex`

**Question**: Is merchant making too many requests?

```
Calculate time window:
  Current time: 2026-02-09 10:30:00
  5 minutes ago: 2026-02-09 10:25:00

Query: How many transactions in last 5 minutes?
  SELECT COUNT(*) FROM transactions 
  WHERE merchant_id = 1 
  AND inserted_at >= '2026-02-09 10:25:00'
  
Result: 3 transactions

Check: Is count >= 10?
  3 < 10 → PASS ✓

Result: {:ok, params} → ALL LAYERS PASSED!
```

**If count was 10 or more**:
```
Error:
{
  "error": {
    "code": "RISK_VELOCITY_EXCEEDED",
    "message": "Too many transactions (10) in last 5 minutes. Max: 10",
    "layer": "risk"
  }
}

HTTP Status: 429 Too Many Requests
STOP HERE → Return error to client
```

**✅ Success**: Only 3 transactions in last 5 minutes, continue...

---

### **🎉 STEP 7: All Validation Passed!**

```
Back in transaction_controller.ex:

case Pipeline.validate(params, context) do
  {:ok, validated_data} ->
    # SUCCESS! Create transaction
    create_transaction(conn, params, merchant, idempotency_key, request_id)
end
```

---

### **STEP 8: Create Transaction in Database**

**File**: `lib/isupay_x/services/transaction_service.ex`

```elixir
def create_transaction(params, merchant, idempotency_key)
```

**What happens**:

```
1. Generate unique transaction ID:
   Data: "1" + "1500" + "2026-02-09T10:30:00Z"
   Hash: SHA-256
   Result: "74786e5f234b4019ae72b7a4946eadffbf7ec575"

2. Calculate request hash (for idempotency):
   Hash of request body: "343f07e3b84f2ae994525adc3d25b60e..."

3. Create transaction record:
   INSERT INTO transactions (
     transaction_id,
     merchant_id,
     payment_method_id,
     amount,              -- 150000 (in paise)
     currency,            -- "INR"
     status,              -- "processing"
     reference_id,        -- "ORDER-12345"
     customer_email,      -- "customer@example.com"
     customer_phone,      -- "+919876543210"
     idempotency_key,     -- "order-12345-payment-1"
     idempotency_hash,    -- "343f07e3..."
     ip_address,          -- "127.0.0.1"
     user_agent,          -- "PostmanRuntime/7.51.0"
     inserted_at,         -- NOW()
     updated_at           -- NOW()
   ) VALUES (...)

4. Database returns:
   Transaction #42 created successfully
   
5. Fetch created transaction:
   %Transaction{
     id: 42,
     transaction_id: "74786e5f234b4019ae72b7a4946eadffbf7ec575",
     status: "processing",
     amount: 150000,
     ...
   }
```

**✅ Transaction saved to database!**

---

### **STEP 9: Publish Event (Webhook Notification)**

**File**: `lib/isupay_x/events/publisher.ex`

```elixir
Publisher.publish_transaction_event(
  "transaction.processing",
  transaction,
  merchant.id
)
```

**What happens**:

```
1. Generate event ID:
   "evt_bd79a9da389f4b15210c240519b9f820"

2. Build event envelope:
   %{
     event_id: "evt_bd79a9da389f4b15210c240519b9f820",
     event_type: "transaction.processing",
     version: "1.0",
     timestamp: "2026-02-09T10:30:00Z",
     source: "isupay_x",
     correlation_id: "74786e5f234b4019ae72b7a4946eadffbf7ec575",
     data: %{
       transaction_id: "74786e5f...",
       status: "processing",
       amount: 150000,
       currency: "INR",
       merchant_id: 1
     }
   }

3. Broadcast to Phoenix.PubSub topics:
   - "txn:transaction:processing:1"
   - "txn:*"

4. Log event:
   [info] Published event: transaction.processing [evt_bd79a9da...]
```

---

### **STEP 10: Subscribers Receive Event**

**File**: `lib/isupay_x/events/notification_handler.ex`

```elixir
# This GenServer is always listening
def handle_info({:transaction_event, event}, state) do
  # Simulate webhook delivery
  IO.puts("📤 Webhook Notification Simulated")
  IO.puts("Event Type: #{event.event_type}")
  IO.puts("Payload: #{Jason.encode!(event)}")
  
  # In production, this would:
  # 1. HTTP POST to merchant's webhook_url
  # 2. Sign payload with webhook_secret
  # 3. Retry on failure (3 attempts)
  # 4. Store in dead_letter_queue if all retries fail
  
  {:noreply, state}
end
```

**Console output**:
```
[info] 📤 Webhook Notification Simulated
Event Type: transaction.processing
Event ID: evt_bd79a9da389f4b15210c240519b9f820
Merchant ID: 1
Payload: {"event_id":"evt_...","event_type":"transaction.processing",...}
```

**✅ Webhook notification sent!**

---

### **STEP 11: Cache Response (For Idempotency)**

**File**: `lib/isupay_x/services/idempotency_service.ex`

```elixir
cache_response(idempotency_key, params, response, status_code)
```

**What happens**:

```
1. Prepare cache entry:
   INSERT INTO idempotency_cache (
     idempotency_key,    -- "order-12345-payment-1"
     request_hash,       -- "343f07e3..."
     response_body,      -- '{"success": true, "data": {...}}'
     status_code,        -- 201
     expires_at,         -- NOW() + 24 hours
     inserted_at         -- NOW()
   ) VALUES (...)
   ON CONFLICT (idempotency_key) DO UPDATE ...

2. Cache stored successfully
```

**Why?**
```
If merchant sends exact same request again within 24 hours:
→ Return this cached response
→ Don't create duplicate transaction
```

**✅ Response cached!**

---

### **STEP 12: Return Success Response to Client**

**Back in transaction_controller.ex**:

```elixir
conn
|> put_status(201)
|> json(%{
  success: true,
  data: %{
    transaction_id: "74786e5f234b4019ae72b7a4946eadffbf7ec575",
    status: "processing",
    amount: 1500.00,  # Converted back from paise
    currency: "INR",
    payment_method: 1,
    reference_id: "ORDER-12345",
    created_at: "2026-02-09T10:30:00Z"
  },
  metadata: %{
    request_id: "req_abc123...",
    timestamp: "2026-02-09T10:30:00.216000Z",
    version: "v1"
  }
})
```

**HTTP Response**:
```http
HTTP/1.1 201 Created
Content-Type: application/json

{
  "success": true,
  "data": {
    "transaction_id": "74786e5f234b4019ae72b7a4946eadffbf7ec575",
    "status": "processing",
    "amount": 1500.0,
    "currency": "INR",
    "payment_method": 1,
    "reference_id": "ORDER-12345",
    "created_at": "2026-02-09T10:30:00Z"
  },
  "metadata": {
    "request_id": "req_abc123...",
    "timestamp": "2026-02-09T10:30:00.216000Z",
    "version": "v1"
  }
}
```

**✅ Response sent to client!**

---

### **STEP 13: Merchant's Frontend Receives Response**

**In merchant's JavaScript**:
```javascript
fetch(...)
  .then(response => response.json())
  .then(data => {
    if (data.success) {
      // Show success message to customer
      console.log("Payment initiated:", data.data.transaction_id)
      showSuccess("Payment of ₹1500 is being processed")
      
      // Redirect to confirmation page
      window.location.href = '/payment-success?txn=' + data.data.transaction_id
    }
  })
```

**Customer sees**:
```
✓ Payment Successful!
Transaction ID: 74786e5f234b4019ae72b7a4946eadffbf7ec575
Amount: ₹1,500.00
Status: Processing

We'll notify you once payment is confirmed.
```

---

## 📊 Timeline Summary

```
Time    Step    What Happened
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
0ms     →       Request arrives at server
1ms     ✓       Router: Send to transaction_controller
2ms     ✓       Extract headers (API key, idempotency key)
4ms     ✓       Database: Find merchant (1 query)
6ms     ✓       Database: Check idempotency cache (1 query)
8ms     ✓       Layer 1: Schema validation (in-memory checks)
11ms    ✓       Layer 2: Entity validation (3 queries)
13ms    ✓       Layer 3: Business rules (2 queries)
14ms    ✓       Layer 4: Compliance (in-memory calculation)
16ms    ✓       Layer 5: Risk check (1 query)
18ms    ✓       Database: Insert transaction (1 query)
20ms    ✓       Publish event via PubSub
21ms    ✓       Database: Cache response (1 query)
22ms    ✓       Send HTTP response to client
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Total: ~22ms (with database on localhost)
Database queries: 9 total
```

---

## 🔄 What Happens After?

```
Later (in production):

1. Payment processor (UPI/bank) confirms payment
   → Update transaction status: "processing" → "authorized"
   → Publish event: "transaction.authorized"
   → Send webhook to merchant

2. Merchant captures payment (within 5 days)
   → Update transaction status: "authorized" → "captured"
   → Publish event: "transaction.captured"
   → Send webhook to merchant

3. Settlement (T+1 or T+2)
   → Transfer money to merchant's bank account
   → Update transaction metadata

State Machine Flow:
pending → processing → authorized → captured → [DONE]
                ↓           ↓
             failed      cancelled
```

---

## 🎯 Complete Data Flow Diagram

```
┌─────────────────────────────────────────────────────────────────┐
│                    MERCHANT'S FRONTEND                          │
│  (Customer clicks "Pay ₹1500")                                 │
└────────────────────────┬────────────────────────────────────────┘
                         │
                         ↓ HTTP POST /api/v1/transactions
                         │ Headers: X-Api-Key, Idempotency-Key
                         │ Body: {amount, currency, payment_method, ...}
                         │
┌────────────────────────▼────────────────────────────────────────┐
│                  PHOENIX WEB SERVER                             │
├─────────────────────────────────────────────────────────────────┤
│  1. Endpoint.ex → Parses JSON, adds logging                    │
│  2. Router.ex → Routes to TransactionController                │
│  3. TransactionController.create()                             │
│     ├─ Extract headers                                         │
│     ├─ Authenticate (find merchant)                            │
│     ├─ Check idempotency                                       │
│     └─ Run validation pipeline ──────┐                         │
└──────────────────────────────────────┼─────────────────────────┘
                                       │
                                       ↓
┌────────────────────────────────────────────────────────────────┐
│               VALIDATION PIPELINE                               │
├─────────────────────────────────────────────────────────────────┤
│  Layer 1: SchemaValidator                                      │
│  └─ Check: Required fields? Valid types? Positive amount?      │
│     ✅ Pass → Continue                                          │
│     ❌ Fail → Return 400 Bad Request                            │
│                                                                 │
│  Layer 2: EntityValidator                                      │
│  └─ Query: Merchant active? KYC approved? Payment method OK?   │
│     ✅ Pass → Continue                                          │
│     ❌ Fail → Return 403 Forbidden                              │
│                                                                 │
│  Layer 3: BusinessRuleValidator                                │
│  └─ Check: Amount within limits? (3 checks)                    │
│     ✅ Pass → Continue                                          │
│     ❌ Fail → Return 422 Unprocessable Entity                   │
│                                                                 │
│  Layer 4: ComplianceValidator                                  │
│  └─ Check: Large amount? Add flag if needed                    │
│     ✅ Always passes (never blocks)                             │
│                                                                 │
│  Layer 5: RiskValidator                                        │
│  └─ Query: Too many transactions recently?                     │
│     ✅ Pass → All layers complete!                              │
│     ❌ Fail → Return 429 Too Many Requests                      │
└──────────────────────┬──────────────────────────────────────────┘
                       │
                       ↓ All validation passed
                       │
┌──────────────────────▼──────────────────────────────────────────┐
│              TRANSACTION SERVICE                                │
├─────────────────────────────────────────────────────────────────┤
│  1. Generate transaction_id (SHA-256 hash)                     │
│  2. Create transaction record                                  │
│  3. INSERT INTO transactions (...)                             │
│  4. Publish event via PubSub                                   │
│  5. Cache response for idempotency                             │
└──────────────────────┬──────────────────────────────────────────┘
                       │
                ┌──────┴──────┐
                │             │
                ↓             ↓
┌───────────────────┐  ┌──────────────────────┐
│    DATABASE       │  │   EVENT SYSTEM       │
├───────────────────┤  ├──────────────────────┤
│ SQLite Tables:    │  │ Phoenix.PubSub       │
│ • transactions    │  │    ↓                 │
│ • idempotency_    │  │ NotificationHandler  │
│   cache           │  │    ↓                 │
│ • merchants       │  │ 📤 Webhook Delivery  │
│ • payment_methods │  │ (simulated)          │
└───────────────────┘  └──────────────────────┘
                       
                ↓
┌───────────────────────────────────────────────────────────────┐
│              RESPONSE TO CLIENT                               │
├───────────────────────────────────────────────────────────────┤
│  HTTP 201 Created                                             │
│  {                                                            │
│    "success": true,                                           │
│    "data": {                                                  │
│      "transaction_id": "74786e5f...",                         │
│      "status": "processing",                                  │
│      "amount": 1500.00                                        │
│    }                                                          │
│  }                                                            │
└───────────────────────────────────────────────────────────────┘
```

---

## ⚡ Error Flow Example

**What if validation fails?**

```
Request with negative amount: -500
    ↓
Router → Controller → Validation Pipeline
    ↓
Layer 1: SchemaValidator
    check_amount(-500)
    → Amount must be > 0
    → FAIL!
    ↓
Return immediately (no further layers run):
    {
      "success": false,
      "error": {
        "code": "SCHEMA_INVALID_AMOUNT",
        "message": "Amount must be greater than 0",
        "layer": "schema"
      }
    }
    ↓
HTTP 400 Bad Request
    ↓
No database write
No event published
No webhook sent
```

**Key point**: If ANY layer fails, we **immediately** return an error. We don't waste time running the other layers!

---

## 🎓 Key Concepts in Action

### **1. Short-Circuit Validation**
```elixir
with {:ok, data} <- Layer1.validate(params),  # ← If this fails...
     {:ok, data} <- Layer2.validate(data),    # ← ...these never run
     {:ok, data} <- Layer3.validate(data),
     {:ok, data} <- Layer4.validate(data),
     {:ok, data} <- Layer5.validate(data) do
  # Only runs if ALL passed
end
```

### **2. Idempotency**
```
Request 1: idempotency_key = "abc-123"
→ Creates transaction #42
→ Caches response

Request 2: SAME idempotency_key = "abc-123", SAME body
→ Returns cached response
→ No new transaction (still #42)

Request 3: SAME idempotency_key = "abc-123", DIFFERENT body
→ Returns 409 Conflict
→ No transaction created
```

### **3. Event-Driven Architecture**
```
Transaction created
    ↓ (automatic)
Event published via PubSub
    ↓ (automatic)
Subscribers receive event
    ↓ (automatic)
Webhooks sent
```

### **4. State Machine**
```
Status can only transition in valid ways:
processing → authorized ✅
processing → captured ❌ (invalid! Must go through authorized first)
```

---

## 📝 Summary: The Complete Journey

```
1. Customer clicks "Pay" on merchant's website
2. Merchant's app sends POST request to our API
3. Phoenix receives request, routes to controller
4. Controller authenticates merchant via API key
5. Controller checks if request is duplicate (idempotency)
6. Pipeline runs 5 validators sequentially
7. If ALL pass → Create transaction in database
8. Publish event via PubSub
9. Event handlers send webhooks (simulated)
10. Cache response for future duplicate detection
11. Return success JSON to merchant
12. Merchant shows confirmation to customer

Total time: ~20-30ms
Database queries: ~9 queries
Success rate: >99% (if validation passes)
```

---

## 🎯 Why This Architecture?

**Separation of Concerns**:
- Each validator has ONE job
- Easy to test each layer independently
- Easy to add new validators

**Fail Fast**:
- Stop at first error
- Don't waste time on invalid requests
- Clear error messages

**Reliability**:
- Idempotency prevents duplicates
- Events ensure webhooks are sent
- State machine prevents invalid transitions

**Performance**:
- Validation runs in memory (fast)
- Database queries are indexed (fast)
- PubSub is non-blocking (doesn't slow response)

---

**You now understand the complete flow from start to finish!** 🎉

Every file, every function, every database query - you've seen how they all work together to process a payment safely and reliably.
