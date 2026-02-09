# iSupayX Payment Gateway - Complete Beginner's Guide

**A step-by-step explanation for someone new to Elixir, Phoenix, and SQLite**

---

## Table of Contents
1. [What is This Project?](#what-is-this-project)
2. [Technology Stack Explained](#technology-stack-explained)
3. [Project Structure](#project-structure)
4. [Database Layer (SQLite + Ecto)](#database-layer)
5. [Validation Pipeline (The Heart of the System)](#validation-pipeline)
6. [API Endpoint (How Requests Work)](#api-endpoint)
7. [Event System (Notifications)](#event-system)
8. [Concurrency Control (Race Conditions)](#concurrency-control)
9. [Key Elixir Concepts Used](#key-elixir-concepts)
10. [How to Test](#how-to-test)

---

## What is This Project?

**iSupayX** is a **payment gateway** - think of it like a gatekeeper that:
- Accepts payment requests (UPI, credit card, debit card, net banking)
- Validates each request through **5 security layers**
- Creates a transaction record in the database
- Sends notifications about the transaction
- Prevents duplicate/fraudulent transactions

**Real-world analogy**: Like a bouncer at a club who checks:
1. Do you have a valid ID? (Schema validation)
2. Are you on the guest list? (Entity validation)
3. Are you old enough? (Business rules)
4. Should we report you to authorities? (Compliance)
5. Have you been here too many times today? (Risk/velocity)

---

## Technology Stack Explained

### 1. **Elixir** (Programming Language)
- Built on top of **Erlang** (designed for telecom systems, super reliable)
- Functional programming language (no loops, no mutable variables)
- Runs on the **BEAM virtual machine** (handles millions of concurrent connections)
- Famous for: WhatsApp backend, Discord

**Why Elixir for payments?**
- **Fault-tolerant**: If one process crashes, others keep running
- **Concurrent**: Can handle millions of transactions simultaneously
- **Pattern matching**: Makes validation code clean and safe

### 2. **Phoenix** (Web Framework)
- Like Express.js for Node or Django for Python
- But designed for **real-time, concurrent** applications
- Handles HTTP requests and routes them to controllers

### 3. **Ecto** (Database Library)
- Think of it as an ORM (Object-Relational Mapper)
- Translates Elixir code to SQL queries
- Handles migrations, schemas, validations

### 4. **SQLite** (Database)
- Lightweight database (no separate server needed)
- Perfect for development/testing
- In production, you'd use PostgreSQL

---

## Project Structure

```
iServeU_hackathon/
├── lib/
│   ├── isupay_x/              # Business logic (the "brain")
│   │   ├── payments/          # Database schemas (Merchant, Transaction, etc.)
│   │   ├── validation/        # 5-layer validation pipeline
│   │   ├── services/          # Transaction & idempotency services
│   │   ├── events/            # Event publishing & handling
│   │   └── concurrency/       # Mutex for race condition prevention
│   │
│   ├── isupay_x_web/          # HTTP/API layer (the "interface")
│   │   ├── controllers/       # Handle incoming requests
│   │   └── router.ex          # Route /api/v1/transactions to controller
│   │
│   └── isupay_x/application.ex  # Starts the app (supervisor tree)
│
├── priv/repo/
│   ├── migrations/            # Database schema changes (version control for DB)
│   └── seeds.exs              # Test data (merchants, payment methods)
│
├── config/                    # Configuration files
├── test/                      # Automated tests
└── mix.exs                    # Dependencies (like package.json)
```

---

## Database Layer

### What is SQLite?

SQLite is a **file-based database** - your entire database is just one file:
```
isupay_x_dev.db  (lives in your project folder)
```

### What is Ecto?

Ecto is the **translator** between Elixir and SQL. Instead of writing SQL:
```sql
SELECT * FROM merchants WHERE api_key = 'test_key_merchant_001';
```

You write Elixir:
```elixir
Repo.get_by(Merchant, api_key: "test_key_merchant_001")
```

### Database Tables We Created

#### 1. **merchants** (Who can accept payments?)
```
┌─────────────────────────────────────────────┐
│ id | name      | api_key   | kyc_status    │
├─────────────────────────────────────────────┤
│ 1  | Merchant1 | test_001  | approved      │
│ 2  | Merchant2 | test_002  | pending       │
└─────────────────────────────────────────────┘
```

#### 2. **payment_methods** (What payment types?)
```
┌──────────────────────────────────────────────┐
│ id | code         | min_amount | max_amount │
├──────────────────────────────────────────────┤
│ 1  | upi          | 100        | 20000000   │ (in paise)
│ 2  | credit_card  | 10000      | 50000000   │
└──────────────────────────────────────────────┘
```

#### 3. **transactions** (Actual payment records)
```
┌─────────────────────────────────────────────────────────────┐
│ id | merchant_id | amount  | status     | transaction_id   │
├─────────────────────────────────────────────────────────────┤
│ 1  | 1           | 150000  | processing | 74786e5f...      │
│ 2  | 1           | 250000  | captured   | 83927a1b...      │
└─────────────────────────────────────────────────────────────┘
```

### Migrations (How We Created Tables)

**Migration** = A recipe for changing the database

Example: `20260209000001_create_merchants.exs`
```elixir
defmodule IsupayX.Repo.Migrations.CreateMerchants do
  use Ecto.Migration

  def change do
    create table(:merchants) do
      add :name, :string, null: false
      add :api_key, :string, null: false
      add :kyc_status, :string, default: "not_started"
      
      timestamps()  # Adds inserted_at and updated_at
    end
    
    create unique_index(:merchants, [:api_key])  # No duplicate API keys
  end
end
```

**Run migrations:**
```bash
mix ecto.migrate
```

This creates the actual tables in SQLite.

---

## Validation Pipeline

### The Problem We're Solving

When a payment request comes in, we need to check **many things**:
- Is the data valid?
- Does the merchant exist?
- Can they accept this amount?
- Should we flag it for compliance?
- Are they making too many requests?

**Bad approach**: Check everything in one big function (messy!)

**Good approach**: **Pipeline** - pass data through 5 filters, stop at first failure

### The 5 Layers (Sequential, Stop on First Failure)

```
Request → Layer 1 → Layer 2 → Layer 3 → Layer 4 → Layer 5 → ✓ Success
              ↓        ↓        ↓        ↓        ↓
            400      403      422      201+flag  429
         (bad data) (forbidden) (rules) (comply) (rate limit)
```

#### **Layer 1: Schema Validation** (HTTP 400)
**Question**: Is the data formatted correctly?

```elixir
# lib/isupay_x/validation/schema_validator.ex

def validate(params) do
  errors = []
  
  # Check required fields
  |> check_required(params, "amount")
  |> check_required(params, "currency")
  |> check_required(params, "customer")
  
  # Check amount is positive
  |> check_amount(params["amount"])
  
  # Check email format
  |> check_email(params["customer"]["email"])
  
  case errors do
    [] -> {:ok, params}
    _ -> {:error, build_error_response(errors)}
  end
end
```

**Example failure**:
```json
Request: {"currency": "INR"}  (missing amount)
Response: {
  "error": {
    "code": "SCHEMA_MISSING_FIELD",
    "message": "Required field 'amount' is missing",
    "layer": "schema"
  }
}
```

#### **Layer 2: Entity Validation** (HTTP 403)
**Question**: Do these entities exist and are they active?

```elixir
# lib/isupay_x/validation/entity_validator.ex

def validate(params, context) do
  errors = []
  
  # Check merchant is active
  |> check_merchant_active(context.merchant)
  
  # Check merchant KYC is approved
  |> check_merchant_kyc(context.merchant)
  
  # Check payment method is enabled
  |> check_payment_method(params["payment_method"])
  
  # Check merchant has this payment method
  |> check_merchant_payment_method(context.merchant, payment_method)
  
  case errors do
    [] -> {:ok, enrich_params(params, context)}
    _ -> {:error, build_error_response(errors)}
  end
end
```

**Example failure**:
```json
Request: Uses "test_key_merchant_002_inactive"
Response: {
  "error": {
    "code": "ENTITY_MERCHANT_INACTIVE",
    "message": "Merchant is not active (status: review)",
    "layer": "entity"
  }
}
```

#### **Layer 3: Business Rule Validation** (HTTP 422)
**Question**: Does this transaction meet business limits?

```elixir
# lib/isupay_x/validation/business_rule_validator.ex

def validate(params, context) do
  amount_in_paise = to_paise(params["amount"])  # 1500.00 → 150000
  payment_method = context.payment_method
  
  # Check 1: Payment method limits
  if amount_in_paise < payment_method.min_amount do
    {:error, "Amount below minimum"}
  end
  
  if amount_in_paise > payment_method.max_amount do
    {:error, "Amount above maximum"}
  end
  
  # Check 2: Merchant per-transaction limit
  # Check 3: KYC tier limit
  
  {:ok, params}
end
```

**Example failure**:
```json
Request: {"amount": 250000, "payment_method": "upi"}
(UPI max is ₹200,000)

Response: {
  "error": {
    "code": "RULE_AMOUNT_ABOVE_MAX",
    "message": "Amount exceeds maximum limit",
    "layer": "business_rule"
  }
}
```

#### **Layer 4: Compliance Validation** (HTTP 201 + flags)
**Question**: Should we flag this for regulatory reporting?

**Special**: This layer **NEVER rejects** - it only adds flags

```elixir
# lib/isupay_x/validation/compliance_validator.ex

def validate(params, context) do
  flags = []
  amount_in_paise = to_paise(params["amount"])
  
  # Flag if amount > ₹200,000 (reporting threshold)
  if amount_in_paise > 20_000_000 do
    flags = ["AMOUNT_REPORTING" | flags]
  end
  
  # Add flags to params
  params_with_flags = Map.put(params, :compliance_flags, flags)
  
  {:ok, params_with_flags}  # Always succeeds!
end
```

**Example success with flag**:
```json
Request: {"amount": 250000, "payment_method": "netbanking"}

Response: {
  "success": true,
  "data": {...},
  "metadata": {
    "compliance_flags": ["AMOUNT_REPORTING"]  ← Flag added!
  }
}
```

#### **Layer 5: Risk Validation** (HTTP 429)
**Question**: Is this merchant making too many requests?

```elixir
# lib/isupay_x/validation/risk_validator.ex

def validate(params, context) do
  merchant_id = context.merchant.id
  
  # Count transactions in last 5 minutes
  five_minutes_ago = DateTime.utc_now() |> DateTime.add(-300, :second)
  
  count = Payments.count_recent_transactions(merchant_id, 5)
  
  if count >= 10 do
    {:error, "Too many transactions (velocity limit exceeded)"}
  else
    {:ok, params}
  end
end
```

**Example failure**:
```json
Request: 11th transaction in 5 minutes

Response: {
  "error": {
    "code": "RISK_VELOCITY_EXCEEDED",
    "message": "Too many transactions in last 5 minutes",
    "layer": "risk"
  }
}
```

### How They Work Together (Pipeline.ex)

```elixir
# lib/isupay_x/validation/pipeline.ex

def validate(params, context) do
  # The "with" statement is special - it stops at first error!
  with {:ok, data} <- SchemaValidator.validate(params),
       {:ok, data} <- EntityValidator.validate(data, context),
       {:ok, data} <- BusinessRuleValidator.validate(data, context),
       {:ok, data} <- ComplianceValidator.validate(data, context),
       {:ok, data} <- RiskValidator.validate(data, context) do
    # All passed!
    {:ok, data}
  else
    {:error, error_response} -> {:error, error_response}
  end
end
```

**How `with` works**:
1. Run SchemaValidator
2. If it returns `{:ok, data}`, pass `data` to EntityValidator
3. If it returns `{:error, response}`, jump to `else` block
4. Repeat for all 5 validators
5. Only if ALL succeed, return success

---

## API Endpoint

### The Journey of a Request

```
POST /api/v1/transactions
    ↓
Router (router.ex)
    ↓
Controller (transaction_controller.ex)
    ↓
1. Authenticate (check API key)
    ↓
2. Check Idempotency (seen this request before?)
    ↓
3. Run Validation Pipeline (5 layers)
    ↓
4. Create Transaction (save to database)
    ↓
5. Publish Event (notify listeners)
    ↓
6. Cache Response (for idempotency)
    ↓
7. Return JSON Response
```

### Code Breakdown

#### 1. **Router** (Routes URL to Controller)
```elixir
# lib/isupay_x_web/router.ex

scope "/api/v1", IsupayXWeb do
  pipe_through :api  # JSON API pipeline
  
  post "/transactions", TransactionController, :create
end
```

**Translation**: "When someone POSTs to `/api/v1/transactions`, call `TransactionController.create()`"

#### 2. **Controller** (Handles the Request)
```elixir
# lib/isupay_x_web/controllers/transaction_controller.ex

def create(conn, params) do
  # Extract headers
  api_key = get_req_header(conn, "x-api-key") |> List.first()
  idempotency_key = get_req_header(conn, "idempotency-key") |> List.first()
  
  # The "with" statement again - sequential checks
  with {:ok, merchant} <- authenticate_merchant(api_key),
       {:ok, response, status} <- handle_idempotency(idempotency_key, params, merchant) do
    
    # Check if we should create new transaction or return cached
    case response do
      :create ->
        # Run validation pipeline
        context = %{merchant: merchant}
        
        case Pipeline.validate(params, context) do
          {:ok, validated_data} ->
            # Create transaction
            transaction = TransactionService.create_transaction(params, merchant, idempotency_key)
            
            # Return success
            conn
            |> put_status(201)
            |> json(%{success: true, data: transaction})
          
          {:error, error_response} ->
            # Validation failed - return error
            conn
            |> put_status(error_response.http_status)
            |> json(error_response)
        end
      
      cached_response ->
        # Return cached response (idempotency)
        conn
        |> put_status(status)
        |> json(cached_response)
    end
  else
    {:error, :unauthorized} ->
      send_error_response(conn, 401, "AUTHENTICATION_FAILED", ...)
    
    {:error, :conflict} ->
      send_error_response(conn, 409, "IDEMPOTENCY_CONFLICT", ...)
  end
end
```

### What is `conn`?

`conn` is the **connection struct** - it holds everything about the HTTP request:
```elixir
%Plug.Conn{
  method: "POST",
  request_path: "/api/v1/transactions",
  params: %{"amount" => 1500.00, ...},
  req_headers: [{"x-api-key", "test_key_001"}, ...],
  status: nil,  # Will be set to 201, 400, 403, etc.
  resp_body: nil  # Will be set to JSON response
}
```

### What is `|>` (Pipe Operator)?

The pipe operator passes the result of one function as the first argument to the next:

```elixir
# Without pipe:
json(put_status(conn, 201), %{success: true})

# With pipe (more readable):
conn
|> put_status(201)
|> json(%{success: true})
```

Think of it like a conveyor belt:
```
conn → put_status(201) → json({...}) → Response sent!
```

---

## Event System

### What is Phoenix.PubSub?

**PubSub** = **Pub**lish/**Sub**scribe pattern

**Analogy**: Like a radio station
- **Publisher** (radio station): Broadcasts events on channels
- **Subscriber** (radio receiver): Listens to specific channels

### Our Event System

```
Transaction Created
        ↓
    Publisher
        ↓
  PubSub Broadcasts on Topics:
    - "txn:*"
    - "txn:transaction:processing:1"
        ↓
  Subscribers Listen:
    - NotificationHandler (simulates webhooks)
    - (Could add more: EmailService, SMSService, etc.)
```

### Code Example

#### Publisher
```elixir
# lib/isupay_x/events/publisher.ex

def publish_transaction_event(event_type, transaction, merchant_id) do
  event_id = "evt_#{random_id()}"
  
  # Build event envelope
  event = %{
    event_id: event_id,
    event_type: event_type,  # "transaction.processing"
    version: "1.0",
    timestamp: DateTime.utc_now(),
    source: "isupay_x",
    correlation_id: transaction.transaction_id,
    data: %{
      transaction_id: transaction.transaction_id,
      status: transaction.status,
      amount: transaction.amount,
      merchant_id: merchant_id
    }
  }
  
  # Broadcast to multiple topics
  Phoenix.PubSub.broadcast(
    IsupayX.PubSub,
    "txn:transaction:#{event_type}:#{merchant_id}",
    {:transaction_event, event}
  )
  
  Phoenix.PubSub.broadcast(
    IsupayX.PubSub,
    "txn:*",
    {:transaction_event, event}
  )
end
```

#### Subscriber (GenServer)
```elixir
# lib/isupay_x/events/notification_handler.ex

defmodule IsupayX.Events.NotificationHandler do
  use GenServer
  
  def start_link(_) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end
  
  def init(state) do
    # Subscribe to all transaction events
    Phoenix.PubSub.subscribe(IsupayX.PubSub, "txn:*")
    {:ok, state}
  end
  
  # This function is called when an event is broadcast
  def handle_info({:transaction_event, event}, state) do
    # Simulate sending webhook to merchant
    IO.puts("📤 Webhook Notification Simulated")
    IO.puts("Event Type: #{event.event_type}")
    IO.puts("Payload: #{Jason.encode!(event)}")
    
    {:noreply, state}
  end
end
```

**What is GenServer?**
- **GenServer** = Generic Server
- Long-running process that can receive messages
- Perfect for background workers, subscribers, caches

---

## Concurrency Control

### The Problem: Race Conditions

Imagine two requests hitting at the exact same time trying to increment a counter:

```
Thread 1: Read counter (value = 5)
Thread 2: Read counter (value = 5)  ← Both read 5!
Thread 1: Write counter = 6
Thread 2: Write counter = 6  ← Lost update! Should be 7!
```

### Solution: Mutex (Mutual Exclusion)

**Mutex** = A lock that only one process can hold at a time

```
Thread 1: Acquire lock ✓
Thread 2: Try to acquire lock... (waiting)
Thread 1: Read counter (5) → Increment → Write (6) → Release lock
Thread 2: Acquire lock ✓ → Read counter (6) → Increment → Write (7) → Release lock
```

### Our Implementation (ETS-based)

```elixir
# lib/isupay_x/concurrency/distributed_mutex.ex

def acquire(lock_key, owner_pid, timeout \\ 5000) do
  expires_at = DateTime.utc_now() |> DateTime.add(timeout, :millisecond)
  lock_ref = generate_lock_ref()
  
  # Try to insert lock atomically (succeeds only if key doesn't exist)
  case LockStore.acquire_lock(lock_key, lock_ref, owner_pid, expires_at) do
    {:ok, ^lock_ref} -> {:ok, lock_ref}
    {:error, :already_locked} -> {:error, :locked}
  end
end

def with_lock(lock_key, timeout, func) do
  case acquire(lock_key, self(), timeout) do
    {:ok, lock_ref} ->
      try do
        func.()
      after
        release(lock_key, lock_ref)
      end
    
    {:error, :locked} ->
      {:error, :could_not_acquire_lock}
  end
end
```

**Usage**:
```elixir
DistributedMutex.with_lock("counter_lock", 5000, fn ->
  # This code runs while holding the lock
  # Only one process can execute this at a time
  counter = get_counter()
  update_counter(counter + 1)
end)
```

**What is ETS?**
- **ETS** = Erlang Term Storage
- In-memory table (like Redis, but built-in)
- Super fast, concurrent reads
- Atomic operations

---

## Key Elixir Concepts

### 1. Pattern Matching

```elixir
# Instead of if statements, we match patterns
case status do
  200 -> "Success"
  404 -> "Not found"
  _   -> "Other"
end

# Function clauses (multiple definitions)
def greet(%{name: "Alice"}), do: "Hi Alice!"
def greet(%{name: name}), do: "Hi #{name}!"
```

### 2. Tuples for Success/Error

```elixir
# Instead of throwing exceptions, return tagged tuples
{:ok, result}      # Success case
{:error, reason}   # Error case

# Use with pattern matching
case authenticate(api_key) do
  {:ok, merchant} -> "Authenticated!"
  {:error, :unauthorized} -> "Access denied"
end
```

### 3. Pipe Operator `|>`

```elixir
# Pass result of each function to the next
amount
|> to_paise()
|> validate_min()
|> validate_max()

# Same as:
validate_max(validate_min(to_paise(amount)))
```

### 4. `with` Statement (Pipeline with Early Exit)

```elixir
with {:ok, user} <- authenticate(token),
     {:ok, data} <- fetch_data(user),
     {:ok, result} <- process(data) do
  {:ok, result}
else
  {:error, :unauthorized} -> "Bad token"
  {:error, reason} -> "Error: #{reason}"
end
```

If ANY step returns `{:error, ...}`, jump to `else` block

### 5. Immutability

```elixir
# Variables can't be changed
x = 5
x = x + 1  # This creates a NEW variable, doesn't modify old one

# Lists don't change
list = [1, 2, 3]
new_list = [0 | list]  # [0, 1, 2, 3], original list unchanged
```

### 6. Structs (Like Classes)

```elixir
defmodule User do
  defstruct [:name, :email, age: 0]
end

user = %User{name: "Alice", email: "alice@example.com"}
user.name  # "Alice"
```

---

## How to Test

### 1. **Automated Test Suite**
```bash
bash run_tests.sh
```

This runs 12 test cases automatically:
- Clears old transactions
- Tests each validation layer
- Shows pass/fail for each test

### 2. **Manual Testing (Postman)**

**Step 1**: Start server
```bash
mix phx.server
```

**Step 2**: Send POST request to `http://localhost:4000/api/v1/transactions`

**Headers**:
- `Content-Type: application/json`
- `X-Api-Key: test_key_merchant_001`
- `Idempotency-Key: test-123`

**Body**:
```json
{
  "amount": 1500.00,
  "currency": "INR",
  "payment_method": "upi",
  "reference_id": "ORDER-001",
  "customer": {
    "email": "test@example.com",
    "phone": "+919876543210"
  }
}
```

**Expected Response (201 Created)**:
```json
{
  "success": true,
  "data": {
    "transaction_id": "74786e5f...",
    "status": "processing",
    "amount": 1500.00,
    "currency": "INR",
    "reference_id": "ORDER-001",
    "created_at": "2026-02-09T10:30:00Z"
  },
  "metadata": {
    "request_id": "...",
    "timestamp": "...",
    "version": "v1"
  }
}
```

### 3. **Database Inspection**

```bash
# Open SQLite database
sqlite3 isupay_x_dev.db

# View merchants
SELECT * FROM merchants;

# View transactions
SELECT id, merchant_id, amount, status, inserted_at FROM transactions;

# Exit
.exit
```

---

## Common Commands

### **Setup (First Time)**
```bash
mix deps.get          # Install dependencies (like npm install)
mix ecto.create       # Create database
mix ecto.migrate      # Run migrations (create tables)
mix run priv/repo/seeds.exs  # Seed test data
```

### **Development**
```bash
mix phx.server        # Start server
mix compile           # Compile code
mix test              # Run unit tests
```

### **Database**
```bash
mix ecto.migrate      # Apply new migrations
mix ecto.rollback     # Undo last migration
mix ecto.reset        # Drop DB, recreate, re-migrate, re-seed
```

---

## Key Files Reference

| File | Purpose |
|------|---------|
| `mix.exs` | Project dependencies (like package.json) |
| `config/config.exs` | App configuration |
| `lib/isupay_x/application.ex` | App startup, supervision tree |
| `lib/isupay_x_web/router.ex` | URL routing |
| `lib/isupay_x_web/endpoint.ex` | HTTP server config |
| `lib/isupay_x/validation/pipeline.ex` | Validation orchestration |
| `priv/repo/migrations/` | Database schema versions |
| `priv/repo/seeds.exs` | Test data |

---

## What Makes This System Good?

### 1. **Separation of Concerns**
Each layer has ONE job:
- Schema validator: Check data format
- Entity validator: Check existence/status
- Business rules: Check amount limits
- Compliance: Flag for reporting
- Risk: Check velocity

### 2. **Fail Fast**
Don't waste time checking all 5 layers if the first fails

### 3. **Idempotency**
Same request twice = same response (prevents duplicate charges)

### 4. **Event-Driven**
Transaction created → Event published → Webhooks sent
(Easy to add new listeners without changing transaction code)

### 5. **Concurrency-Safe**
Mutex prevents race conditions in critical sections

### 6. **Testable**
Each validator can be tested independently

---

## Next Steps for Learning

1. **Read the code in this order**:
   - `lib/isupay_x/payments/merchant.ex` (simple schema)
   - `lib/isupay_x/validation/schema_validator.ex` (validation example)
   - `lib/isupay_x/validation/pipeline.ex` (how validators connect)
   - `lib/isupay_x_web/controllers/transaction_controller.ex` (request flow)

2. **Modify something small**:
   - Change the velocity limit from 10 to 5
   - Add a new payment method in seeds.exs
   - Add a new validation rule

3. **Resources**:
   - Elixir official guide: https://elixir-lang.org/getting-started/introduction.html
   - Phoenix guides: https://hexdocs.pm/phoenix/overview.html
   - Ecto guide: https://hexdocs.pm/ecto/getting-started.html

---

## Questions?

If something is unclear, try:
1. Look at the code file mentioned
2. Read the decision_log.md (documents why we made choices)
3. Run the tests and see what breaks
4. Experiment!

**Remember**: Elixir is different from JavaScript/Python, but the concepts (validation, databases, APIs) are the same. The syntax is just different!

---

*Built with ❤️ using Elixir, Phoenix, Ecto, and SQLite*
