# 📁 Important Files Guide - What's Where?

**A beginner-friendly map of where everything lives**

---

## 🎯 Start Here: The Request Journey

When someone makes a payment request, the code flows through these files **in this order**:

```
1. router.ex           → "Where should this request go?"
2. transaction_controller.ex → "Handle the request"
3. pipeline.ex         → "Validate through 5 layers"
4. transaction_service.ex → "Save to database"
5. publisher.ex        → "Send notifications"
```

Let me show you exactly what's in each file...

---

## 📂 Core Files (Must Understand These)

### **1. router.ex** - The Traffic Director
**Location**: `lib/isupay_x_web/router.ex`

**What it does**: Routes URLs to controllers (like a phone directory)

**The entire important code (only 7 lines!)**:
```elixir
defmodule IsupayXWeb.Router do
  use IsupayXWeb, :router

  scope "/api/v1", IsupayXWeb do
    pipe_through :api
    
    post "/transactions", TransactionController, :create  # ← THIS IS THE ONLY ROUTE
  end
end
```

**Translation**:
- When someone POSTs to `/api/v1/transactions`
- Send it to `TransactionController.create()` function

**That's it!** This file just says "transaction requests go to the controller"

---

### **2. transaction_controller.ex** - The Main Handler
**Location**: `lib/isupay_x_web/controllers/transaction_controller.ex`

**What it does**: Receives HTTP requests, validates them, creates transactions

**Key parts explained**:

```elixir
def create(conn, params) do
  # STEP 1: Get headers from the request
  api_key = get_req_header(conn, "x-api-key") |> List.first()
  idempotency_key = get_req_header(conn, "idempotency-key") |> List.first()
  
  # STEP 2: Check if merchant exists (authentication)
  with {:ok, merchant} <- authenticate_merchant(api_key),
  
       # STEP 3: Check if this is a duplicate request
       {:ok, response, status} <- handle_idempotency(idempotency_key, params, merchant) do
    
    case response do
      :create ->
        # NEW TRANSACTION - Run validation
        context = %{merchant: merchant}
        
        case Pipeline.validate(params, context) do
          {:ok, validated_data} ->
            # Validation passed! Create transaction
            transaction = TransactionService.create_transaction(params, merchant, idempotency_key)
            
            # Return success (201 Created)
            json(conn, %{success: true, data: transaction})
          
          {:error, error_response} ->
            # Validation failed - return error (400, 403, 422, 429)
            json(conn, error_response)
        end
      
      cached_response ->
        # DUPLICATE REQUEST - Return cached response
        json(conn, cached_response)
    end
  else
    {:error, :unauthorized} -> 
      # Wrong API key
      send_error_response(conn, 401, ...)
    
    {:error, :conflict} -> 
      # Same idempotency key but different request body
      send_error_response(conn, 409, ...)
  end
end

# Helper: Find merchant by API key
defp authenticate_merchant(api_key) do
  case Payments.get_merchant_by_api_key(api_key) do
    %Merchant{} = merchant -> {:ok, merchant}  # Found!
    nil -> {:error, :unauthorized}              # Not found
  end
end
```

**Translation**:
1. Extract API key and idempotency key from headers
2. Find merchant in database using API key
3. Check if request is duplicate
4. If new → Run validation → Create transaction
5. If duplicate → Return cached response
6. Return JSON response

---

### **3. pipeline.ex** - The Validation Orchestrator
**Location**: `lib/isupay_x/validation/pipeline.ex`

**What it does**: Runs all 5 validators in sequence, stops at first failure

**The entire file (very simple!)**:
```elixir
defmodule IsupayX.Validation.Pipeline do
  alias IsupayX.Validation.{
    SchemaValidator,
    EntityValidator,
    BusinessRuleValidator,
    ComplianceValidator,
    RiskValidator
  }

  def validate(params, context) do
    # Run validators in sequence - stop at first error
    with {:ok, data} <- SchemaValidator.validate(params),
         {:ok, data} <- EntityValidator.validate(data, context),
         {:ok, data} <- BusinessRuleValidator.validate(data, context),
         {:ok, data} <- ComplianceValidator.validate(data, context),
         {:ok, data} <- RiskValidator.validate(data, context) do
      {:ok, data}  # All passed!
    else
      {:error, error_response} -> {:error, error_response}
    end
  end
end
```

**Translation**:
- Pass params through 5 validators like an assembly line
- If any validator returns `{:error, ...}`, stop immediately
- Only if all 5 pass, return `{:ok, data}`

**This is the HEART of the system!**

---

### **4. schema_validator.ex** - Layer 1 (Check Data Format)
**Location**: `lib/isupay_x/validation/schema_validator.ex`

**What it does**: Checks if required fields exist, types are correct, formats are valid

**Key parts**:
```elixir
def validate(params) do
  errors = []
  
  # Check required fields
  errors = check_required(errors, params, "amount")
  errors = check_required(errors, params, "currency")
  errors = check_required(errors, params, "payment_method")
  errors = check_required(errors, params, "customer")
  
  # Check amount is positive
  errors = check_amount(errors, params["amount"])
  
  # Check email format
  errors = check_email(errors, params["customer"]["email"])
  
  # If any errors, return 400 Bad Request
  case errors do
    [] -> {:ok, params}
    _ -> {:error, build_error_response(errors)}
  end
end

defp check_required(errors, params, field) do
  if Map.has_key?(params, field) do
    errors  # Field exists, no error
  else
    # Field missing, add error
    [%{field: field, rule: "required", message: "is required"} | errors]
  end
end

defp check_amount(errors, amount) when is_number(amount) and amount > 0 do
  errors  # Amount is valid
end
defp check_amount(errors, _) do
  # Amount is invalid (negative or not a number)
  [%{field: "amount", rule: "positive", message: "must be > 0"} | errors]
end
```

**Translation**:
- Check: Is "amount" field present? Is it a number? Is it > 0?
- Check: Is "customer.email" in email format? (name@domain.com)
- If any check fails → Return error with details
- If all checks pass → Continue to next layer

---

### **5. entity_validator.ex** - Layer 2 (Check Database Entities)
**Location**: `lib/isupay_x/validation/entity_validator.ex`

**What it does**: Checks if merchant is active, KYC approved, payment method exists

**Key parts**:
```elixir
def validate(params, context) do
  errors = []
  
  # Check merchant is active
  errors = check_merchant_active(errors, context.merchant)
  
  # Check merchant KYC is approved
  errors = check_merchant_kyc(errors, context.merchant)
  
  # Check payment method exists and is active
  errors = validate_payment_method(errors, params)
  
  case errors do
    [] -> {:ok, enrich_params(params, context)}
    _ -> {:error, build_error_response(errors)}
  end
end

defp check_merchant_active(errors, merchant) do
  if merchant.onboarding_status == "activated" do
    errors  # Merchant is active
  else
    # Merchant is not active
    [%{
      field: "merchant",
      rule: "active",
      message: "Merchant is not active (status: #{merchant.onboarding_status})"
    } | errors]
  end
end

defp check_merchant_kyc(errors, merchant) do
  # Accept both "approved" (new) and "verified" (legacy)
  if merchant.kyc_status in ["approved", "verified"] do
    errors  # KYC is approved
  else
    # KYC is not approved
    [%{
      field: "merchant",
      rule: "kyc",
      message: "Merchant KYC is not approved (status: #{merchant.kyc_status})"
    } | errors]
  end
end
```

**Translation**:
- Query database: Is merchant status = "activated"?
- Check: Is KYC status = "approved" or "verified"?
- Check: Does this payment method exist in DB?
- If any check fails → Return 403 Forbidden
- If all checks pass → Continue to next layer

---

### **6. business_rule_validator.ex** - Layer 3 (Check Amount Limits)
**Location**: `lib/isupay_x/validation/business_rule_validator.ex`

**What it does**: Checks if amount is within allowed limits

**Key parts**:
```elixir
def validate(params, context) do
  amount_in_paise = to_paise(params["amount"])  # Convert ₹1500 → 150000 paise
  payment_method = context.payment_method
  
  # CHECK 1: Payment method min/max
  if amount_in_paise < payment_method.min_amount do
    {:error, build_error("Amount below minimum", "RULE_AMOUNT_BELOW_MIN")}
  end
  
  if amount_in_paise > payment_method.max_amount do
    {:error, build_error("Amount exceeds maximum", "RULE_AMOUNT_ABOVE_MAX")}
  end
  
  # CHECK 2: Merchant per-transaction limit
  # CHECK 3: KYC tier limit
  
  {:ok, params}  # All limits passed
end

defp to_paise(amount) do
  round(amount * 100)  # ₹1500.00 → 150000 paise
end
```

**Translation**:
- Convert rupees to paise (avoids decimal errors)
- Check: Is amount >= payment method minimum? (UPI min = ₹1)
- Check: Is amount <= payment method maximum? (UPI max = ₹200,000)
- If any check fails → Return 422 Unprocessable Entity
- If all checks pass → Continue to next layer

---

### **7. compliance_validator.ex** - Layer 4 (Flag Large Amounts)
**Location**: `lib/isupay_x/validation/compliance_validator.ex`

**What it does**: Flags transactions > ₹200,000 for reporting (NEVER rejects)

**The entire file (super simple!)**:
```elixir
def validate(params, context) do
  amount_in_paise = to_paise(params["amount"])
  flags = []
  
  # Flag if amount > ₹200,000
  flags = if amount_in_paise > 20_000_000 do  # 20 million paise = ₹200,000
    ["AMOUNT_REPORTING" | flags]
  else
    flags
  end
  
  # Add flags to params
  params_with_flags = Map.put(params, :compliance_flags, flags)
  
  {:ok, params_with_flags}  # ALWAYS succeeds!
end
```

**Translation**:
- If amount > ₹200,000 → Add "AMOUNT_REPORTING" flag
- NEVER rejects the transaction
- Transaction proceeds to next layer with flag attached

---

### **8. risk_validator.ex** - Layer 5 (Rate Limiting)
**Location**: `lib/isupay_x/validation/risk_validator.ex`

**What it does**: Prevents merchants from making too many requests too quickly

**Key parts**:
```elixir
def validate(params, context) do
  merchant_id = context.merchant.id
  
  # Count transactions in last 5 minutes
  recent_count = Payments.count_recent_transactions(merchant_id, 5)
  
  if recent_count >= 10 do
    # Too many transactions!
    {:error, build_error(
      "Too many transactions (#{recent_count}) in last 5 minutes. Max: 10",
      "RISK_VELOCITY_EXCEEDED"
    )}
  else
    # Within limits
    {:ok, params}
  end
end
```

**Translation**:
- Query database: How many transactions in last 5 minutes?
- If count >= 10 → Return 429 Too Many Requests
- If count < 10 → Allow transaction to proceed

---

### **9. transaction_service.ex** - Database Writer
**Location**: `lib/isupay_x/services/transaction_service.ex`

**What it does**: Creates transaction record in database, publishes event

**Key parts**:
```elixir
def create_transaction(params, merchant, idempotency_key) do
  # Generate unique transaction ID
  transaction_id = generate_transaction_id(params, merchant)
  
  # Calculate hash for idempotency
  idempotency_hash = hash_request_params(params)
  
  # Create transaction record
  transaction = %Transaction{
    transaction_id: transaction_id,
    merchant_id: merchant.id,
    payment_method_id: params.payment_method.id,
    amount: to_paise(params["amount"]),  # Store in paise
    currency: params["currency"],
    status: "processing",  # Initial status
    reference_id: params["reference_id"],
    customer_email: params["customer"]["email"],
    customer_phone: params["customer"]["phone"],
    idempotency_key: idempotency_key,
    idempotency_hash: idempotency_hash
  }
  
  # Save to database
  {:ok, saved_transaction} = Repo.insert(transaction)
  
  # Publish event (webhook notification)
  Publisher.publish_transaction_event(
    "transaction.processing",
    saved_transaction,
    merchant.id
  )
  
  saved_transaction
end

defp generate_transaction_id(params, merchant) do
  # Create unique ID using SHA-256 hash
  data = "#{merchant.id}#{params["amount"]}#{DateTime.utc_now()}"
  :crypto.hash(:sha256, data) |> Base.encode16(case: :lower)
end
```

**Translation**:
- Generate unique transaction ID (like "74786e5f...")
- Create database record with all transaction details
- Save to database
- Publish event so webhooks can be sent
- Return the created transaction

---

### **10. publisher.ex** - Event Broadcaster
**Location**: `lib/isupay_x/events/publisher.ex`

**What it does**: Sends notifications about transaction events

**Key parts**:
```elixir
def publish_transaction_event(event_type, transaction, merchant_id) do
  event_id = "evt_#{generate_random_id()}"
  
  # Build event envelope
  event = %{
    event_id: event_id,
    event_type: event_type,  # "transaction.processing"
    timestamp: DateTime.utc_now(),
    data: %{
      transaction_id: transaction.transaction_id,
      status: transaction.status,
      amount: transaction.amount,
      merchant_id: merchant_id
    }
  }
  
  # Broadcast to subscribers
  Phoenix.PubSub.broadcast(
    IsupayX.PubSub,
    "txn:transaction:#{event_type}:#{merchant_id}",
    {:transaction_event, event}
  )
  
  Logger.info("Published event: #{event_type} [#{event_id}]")
end
```

**Translation**:
- Create event with transaction details
- Broadcast to anyone listening (like webhook service)
- Log that event was published
- Subscribers receive notification and can send webhooks

---

## 📊 Database Files (Your Data Lives Here)

### **11. Merchant Schema** - Who Can Accept Payments?
**Location**: `lib/isupay_x/payments/merchant.ex`

**What it contains**:
```elixir
schema "merchants" do
  field :name, :string
  field :email, :string
  field :api_key, :string
  field :onboarding_status, :string  # "activated" | "review" | "suspended"
  field :kyc_status, :string         # "approved" | "pending" | "not_started"
  field :kyc_tier, :string           # "tier_1" | "tier_2" | "tier_3"
  
  timestamps()
end

# Helper function: Is merchant active?
def active?(%__MODULE__{onboarding_status: "activated"}), do: true
def active?(_), do: false

# Helper function: Is KYC approved?
def kyc_approved?(%__MODULE__{kyc_status: status}) 
  when status in ["approved", "verified"], do: true
def kyc_approved?(_), do: false
```

---

### **12. Transaction Schema** - Payment Records
**Location**: `lib/isupay_x/payments/transaction.ex`

**What it contains**:
```elixir
schema "transactions" do
  field :transaction_id, :string
  field :status, :string  # "processing" | "authorized" | "captured" | "failed"
  field :amount, :integer  # In paise (150000 = ₹1500)
  field :currency, :string
  field :reference_id, :string
  field :customer_email, :string
  field :customer_phone, :string
  field :idempotency_key, :string
  
  belongs_to :merchant, Merchant
  belongs_to :payment_method, PaymentMethod
  
  timestamps()
end

# State machine: Valid status transitions
@valid_transitions %{
  "pending" => ["processing", "failed"],
  "processing" => ["authorized", "failed"],
  "authorized" => ["captured", "cancelled"],
  "captured" => ["refunded"]
}
```

---

## 🗂️ Configuration Files (Settings)

### **13. mix.exs** - Project Dependencies
**Location**: `mix.exs` (root folder)

**What it does**: Lists all libraries the project needs (like package.json)

**Key dependencies**:
```elixir
defp deps do
  [
    {:phoenix, "~> 1.7.0"},           # Web framework
    {:ecto_sql, "~> 3.10"},           # Database toolkit
    {:ecto_sqlite3, "~> 0.12"},       # SQLite driver
    {:jason, "~> 1.2"},               # JSON encoding/decoding
    {:plug_cowboy, "~> 2.5"}          # HTTP server
  ]
end
```

---

### **14. seeds.exs** - Test Data
**Location**: `priv/repo/seeds.exs`

**What it does**: Creates test merchants and payment methods

**Key data**:
```elixir
# Create test merchants
merchant_001 = Repo.insert!(%Merchant{
  name: "Test Merchant 001",
  api_key: "test_key_merchant_001",
  kyc_status: "approved"
})

# Create payment methods
upi = Repo.insert!(%PaymentMethod{
  code: "upi",
  min_amount: 100,        # ₹1.00
  max_amount: 20_000_000  # ₹200,000
})
```

**Run with**: `mix run priv/repo/seeds.exs`

---

## 🎯 Quick Reference: What File Does What?

| File | Purpose | When to Look Here |
|------|---------|-------------------|
| **router.ex** | URL routing | "Where do requests go?" |
| **transaction_controller.ex** | Request handling | "How are requests processed?" |
| **pipeline.ex** | Validation flow | "How do validators connect?" |
| **schema_validator.ex** | Data format checks | "How is data validated?" |
| **entity_validator.ex** | Database checks | "How do we check merchants?" |
| **business_rule_validator.ex** | Amount limits | "How are limits enforced?" |
| **transaction_service.ex** | Database writes | "How are transactions saved?" |
| **publisher.ex** | Event notifications | "How are webhooks sent?" |
| **merchant.ex** | Merchant data | "What merchant data exists?" |
| **transaction.ex** | Transaction data | "What transaction data exists?" |

---

## 🚀 File Reading Order for Beginners

**Day 1**: Understand the flow
1. `router.ex` - See the URL route
2. `transaction_controller.ex` - See how requests are handled
3. `pipeline.ex` - See how validators connect

**Day 2**: Understand validation
4. `schema_validator.ex` - See Layer 1
5. `entity_validator.ex` - See Layer 2
6. `business_rule_validator.ex` - See Layer 3

**Day 3**: Understand data
7. `merchant.ex` - See merchant structure
8. `transaction.ex` - See transaction structure
9. `transaction_service.ex` - See how data is saved

**Day 4**: Understand events
10. `publisher.ex` - See event publishing

---

## 💡 Pro Tips

**To find a file quickly**:
```bash
# In VS Code: Press Ctrl+P, then type filename
# Example: Type "pipeline" and hit Enter
```

**To search for text in all files**:
```bash
# In VS Code: Press Ctrl+Shift+F
# Type what you're looking for (like "validate")
```

**Files you can IGNORE for now**:
- Anything in `deps/` - External libraries
- Anything in `_build/` - Compiled code
- Anything in `test/` - Automated tests
- `config/` - Just settings

**Focus on files in**:
- `lib/isupay_x/` - Business logic
- `lib/isupay_x_web/` - HTTP/API layer

---

You now have a complete map of where everything lives! Start with `router.ex` and follow the journey. 🎯
