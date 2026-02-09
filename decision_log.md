# Decision Log - iSupayX Payment Gateway Implementation

## Approach & Prioritization

### Time Allocation Strategy (180 minutes total)
1. **Project Setup & Database (30 min)** - Foundation first
2. **Core Validation Pipeline (45 min)** - Critical path requirement
3. **API Endpoint & Idempotency (30 min)** - User-facing functionality  
4. **Event System & Concurrency (30 min)** - Async requirements
5. **Testing & Documentation (30 min)** - Verification & explanation
6. **Buffer (15 min)** - Handling unexpected issues

### What I Tackled First
1. **Phoenix API-only setup** - No frontend needed, kept it lean
2. **Database migrations** - Can't test without data layer
3. **Ecto schemas with helper functions** - Encapsulate business logic early
4. **Validation pipeline** - Core requirement, built sequentially
5. **Controller & services** - Wire everything together
6. **Event system** - Async non-blocking requirements
7. **Documentation** - What you're reading now

### Why This Order?
- **Bottom-up approach**: Database → Business Logic → API → Events
- **Test early**: Seeded database allows manual testing immediately
- **Fail fast**: Validation pipeline catches errors before database writes
- **Event system last**: Non-blocking, doesn't affect transaction creation success

---

## AI Interaction Log

### Example 1: Initial Project Structure ❌→✅
**AI Suggestion**: Create a full Phoenix web application with LiveView
**What was wrong**: Spec requires API-only, no UI needed
**My fix**: 
```elixir
# In mix.exs - removed unnecessary dependencies
# Kept only: phoenix, phoenix_ecto, phoenix_pubsub, plug_cowboy
# Removed: phoenix_html, phoenix_live_view, gettext, etc.
```
**Reason**: Smaller attack surface, faster compile times, follows "API-only" requirement

---

### Example 2: KYC Status Enum Values ❌→✅
**AI Suggestion**: Use only new KYC status values ("approved", "rejected", "not_started")
**What was wrong**: Spec mentions "legacy + new enum values" - must support both
**My fix**:
```elixir
# In merchant.ex
def kyc_approved?(%__MODULE__{kyc_status: status}) 
  when status in ["approved", "verified"], do: true

# Migration allows both:
#   Legacy: "pending" | "verified" | "rejected"
#   New: "not_started" | "in_progress" | "approved" | "rejected"
```
**Reason**: Backward compatibility requirement explicitly stated in Test Case C.TC5

---

### Example 3: Amount Storage Format ❌→✅
**AI Suggestion**: Store amounts as `decimal` type in database
**What was wrong**: 
- Decimal comparisons can have floating point issues
- Spec mentions "smallest currency unit"
**My fix**:
```elixir
# Store in paise (1 INR = 100 paise)
add :amount, :integer, null: false

# Convert in validation layer
defp to_paise(amount), do: round(amount * 100)

# Convert back in API response
amount: transaction.amount / 100
```
**Reason**: Avoids floating point errors, follows financial best practice

---

### Example 4: Idempotency Conflict Detection ❌→✅
**AI Suggestion**: Just check if idempotency_key exists
**What was wrong**: Spec requires "same key + different body → 409 Conflict"
**My fix**:
```elixir
# Hash the request body
request_hash = :crypto.hash(:sha256, Jason.encode!(params))
              |> Base.encode16(case: :lower)

# Store hash with key
# On lookup: compare hashes to detect body changes
case cached.request_hash do
  ^request_hash -> return_cached()
  _ -> {:error, :conflict}  # Body changed!
end
```
**Reason**: Spec Test Case C.TC9 explicitly requires conflict detection

---

### Example 5: Compliance Layer Behavior ❌→✅
**AI Suggestion**: Compliance layer should return 422 error when amount > ₹200K
**What was wrong**: Spec says "Transaction should still succeed but be FLAGGED"
**My fix**:
```elixir
def validate(params, _context) do
  compliance_flags = []
  |> check_reporting_threshold(amount_paise)
  
  # Never return error - just flag
  {:ok, Map.put(params, :compliance_flags, compliance_flags)}
end
```
**Test Case C.TC8**: "Expected: 201 (transaction succeeds but is FLAGGED, not blocked)"

---

### Example 6: Validation Pipeline Short-Circuit ❌→✅
**AI Suggestion**: Run all validators and collect all errors
**What was wrong**: Spec says "Execution must stop at the first failure"
**My fix**:
```elixir
def validate(params, context) do
  with {:ok, data} <- SchemaValidator.validate(params),
       {:ok, data} <- EntityValidator.validate(data, context),
       {:ok, data} <- BusinessRuleValidator.validate(data, context),
       {:ok, data} <- ComplianceValidator.validate(data, context),
       {:ok, data} <- RiskValidator.validate(data, context) do
    {:ok, data}
  end
end
```
**Reason**: Elixir's `with` stops at first `{:error, _}` - perfect for this requirement

---

## Contradictions Found & Resolutions

### Contradiction 1: Transaction State Names
**Source Doc**: Uses "pending", "processing", "authorized", "captured", "failed"
**Question Paper**: Implies "pending" → "processing" happens on creation

**Resolution**: 
- Created comprehensive state machine in `transaction.ex`
- Transaction starts in "processing" (not "pending")
- Defined explicit valid transitions map
- Prevents invalid transitions (e.g., "failed" → "captured")

**Impact**: State machine prevents data corruption from invalid state changes

---

### Contradiction 2: Payment Method Limits
**Spec**: "UPI max is 200,000 INR"
**Reality**: What about merchant-specific overrides?

**Resolution**: Three-tier limit system
1. **Payment Method limits** (table: payment_methods.min_amount, max_amount)
2. **Merchant overrides** (table: merchant_payment_methods.per_transaction_limit)
3. **KYC tier limits** (code: Merchant.transaction_limit/1)

**Check order**: All three must pass (most restrictive wins)

---

### Contradiction 3: Error Response Structure
**Requirement**: "Structured error with layer, code, message, details"
**Question**: What about metadata (request_id, timestamp)?

**Resolution**: Added metadata envelope to all responses
```json
{
  "success": false,
  "error": { "layer": "...", "code": "...", "message": "...", "details": [] },
  "metadata": { "request_id": "...", "timestamp": "...", "version": "v1" }
}
```
**Reason**: Production systems need request tracking for debugging

---

## Hidden Dependencies & Impact

### Dependency 1: Merchant-Payment Method Association
**Hidden requirement**: Not just N:N relationship - join table has **attributes**
**Quote from spec**: "join table connecting merchants and payment methods, which also stores extra attributes"

**Impact**: 
- Created `MerchantPaymentMethod` schema with fields like `per_transaction_limit`
- Allows per-merchant customization of payment methods
- Entity validator checks this association is active

**Code impact**: Extra validation layer + more complex queries

---

### Dependency 2: Event Mailbox Back-Pressure
**Hidden requirement**: "If subscriber mailbox exceeds 100 messages: drop non-critical events"
**Critical events**: "authorized", "failed" must NEVER be dropped

**Impact**:
```elixir
{:message_queue_len, queue_len} = Process.info(self(), :message_queue_len)

if queue_len > 100 and event.event_type not in @critical_events do
  Logger.warning("Back-pressure: dropping #{event.event_type}")
  # Don't process
else
  handle_event_with_retry(event, 0)
end
```

**Reason**: Prevents subscriber from crashing under load

---

### Dependency 3: Lock TTL & Stale Lock Cleanup
**Hidden requirement**: "Automatic expiration of stale locks"

**Problem**: If process crashes while holding lock, lock never released

**Solution**: Store expiry timestamp with lock
```elixir
expires_at = DateTime.utc_now() |> DateTime.add(ttl, :millisecond)
:ets.insert(@table, {key, lock_ref, owner, expires_at})

# On acquire attempt: check expiry
if DateTime.compare(DateTime.utc_now(), exp) == :gt do
  :ets.delete(@table, key)  # Lock expired, remove it
  retry_acquire()
end
```

**Impact**: Prevents deadlocks from crashed processes

---

## Architecture Decisions

### Decision 1: Phoenix vs Plug
**Chose**: Phoenix (API-only mode)

**Why**:
- Phoenix.PubSub built-in (required for events)
- Phoenix.Endpoint handles JSON parsing automatically
- Better error handling than raw Plug
- Familiar ecosystem (Ecto integration)

**Trade-off**: Slightly larger dependency footprint vs pure Plug

---

### Decision 2: ETS vs Agent for Lock Storage
**Chose**: ETS with GenServer wrapper

**Why**:
- ETS allows concurrent reads (`:read_concurrency`)
- Better performance for high-throughput locking
- GenServer just manages table lifecycle
- `insert_new` is atomic - perfect for lock acquisition

**Trade-off**: More complex than Agent, but much faster

---

### Decision 3: Module Structure
**Chose**: Context-based organization
```
lib/
  isupay_x/
    payments/          # Schemas: Merchant, Transaction, PaymentMethod
    validation/        # 5 validators + pipeline
    services/          # TransactionService, IdempotencyService
    concurrency/       # LockStore, DistributedMutex
    events/            # Publisher, NotificationHandler, DeadLetterQueue
  isupay_x_web/
    controllers/       # TransactionController
```

**Why**:
- Clear separation of concerns
- Easy to locate code
- Follows Phoenix conventions
- Testability: can test validators independently

---

### Decision 4: Validation Pipeline with `with`
**Chose**: Elixir's `with` statement for sequential validation

**Why**:
- Automatic short-circuit on first error (spec requirement!)
- Clean, readable code
- Each validator returns `{:ok, enriched_data}` or `{:error, response}`
- Data flows through pipeline, getting enriched at each stage

**Example flow**:
```
params → SchemaValidator (add types) 
      → EntityValidator (add :merchant, :payment_method)
      → BusinessRuleValidator (add :amount_paise)
      → ComplianceValidator (add :compliance_flags)
      → RiskValidator (final check)
      → {:ok, fully_validated_data}
```

---

### Decision 5: Transaction State Machine in Schema
**Chose**: Put state transition logic in Transaction schema

**Why**:
- Business logic close to data
- Prevents invalid state changes at schema level
- Can't accidentally bypass validation by direct DB update
- Explicit valid transitions map

**Code**:
```elixir
@valid_transitions %{
  "pending" => ["processing", "failed"],
  "processing" => ["authorized", "failed"],
  "authorized" => ["captured", "cancelled"],
  "captured" => ["refunded"],
  "failed" => [],    # Terminal state
  "cancelled" => [], # Terminal state
  "refunded" => []   # Terminal state
}

def transition(transaction, new_state) do
  if valid_transition?(transaction.status, new_state) do
    # Update with timestamp
  else
    add_error(:status, "invalid transition")
  end
end
```

---

## What I Would Do Differently (With More Time)

### 1. GraphQL Instead of REST
**Current**: REST with POST /api/v1/transactions  
**Better**: GraphQL mutations with typed schema
**Why**: 
- Client can request exactly what they need
- Built-in validation from SDL schema
- Better error granularity
- Easier API versioning

---

### 2. Background Job Queue for Events
**Current**: GenServer-based event handlers  
**Better**: Oban (persistent job queue)
**Why**:
- Events survive app restart (persisted to DB)
- Better retry control with exponential backoff
- Cron-like scheduling for cleanup tasks
- Dead letter queue is built-in

---

### 3. Telemetry & Metrics
**Current**: Basic logging  
**Better**: Full telemetry pipeline with Prometheus metrics
**Metrics to track**:
- Validation layer failure rates (which layer fails most?)
- Transaction creation latency (p50, p95, p99)
- Idempotency cache hit rate
- Lock acquisition wait times
- Event processing lag

---

### 4. Comprehensive Integration Tests
**Current**: Manual testing with curl  
**Better**: Full test suite covering all 10 test cases
**What's missing**:
```elixir
test "TC9: Idempotency - same key, same body returns cached" do
  # First request
  # Second request with same headers + body
  # Assert 200 OK with same response
end

test "TC9: Idempotency - same key, different body returns 409" do
  # First request
  # Second request with same key but different amount
  # Assert 409 Conflict
end
```

---

### 5. API Rate Limiting with Token Bucket
**Current**: Simple velocity check (count transactions in 5 min window)  
**Better**: Token bucket algorithm with Redis
**Why**:
- More granular control
- Burst allowance
- Per-merchant rate limits
- Doesn't require counting all transactions

---

### 6. Webhook Delivery System
**Current**: Simulated logging  
**Better**: Actual HTTP webhook delivery with:
- Signature verification (HMAC-SHA256)
- Retry with exponential backoff
- Webhook delivery status tracking
- Merchant dashboard to view webhook history

---

### 7. Database Connection Pooling Tuning
**Current**: Default pool_size: 5  
**Better**: Tuned based on concurrency tests
**Formula**: `pool_size = (core_count * 2) + effective_spindle_count`
**For SQLite**: Limited by write concurrency, might need WAL mode

---

## Known Limitations

### Limitation 1: SQLite Write Concurrency
**Issue**: SQLite has poor write concurrency (single writer at a time)  
**Impact**: High transaction volume will bottleneck  
**Workaround**: Enable WAL mode, batch writes  
**Production fix**: Migrate to PostgreSQL

---

### Limitation 2: No Authentication Beyond API Key
**Issue**: API key in headers is not secure  
**Impact**: If key leaks, anyone can create transactions  
**Production fix**: 
- Implement OAuth 2.0 / JWT tokens
- Request signing (HMAC of body + timestamp)
- IP whitelisting per merchant

---

### Limitation 3: Event Delivery Not Guaranteed
**Issue**: If NotificationHandler crashes, events are lost (not persisted before processing)  
**Impact**: Merchant might miss transaction notifications  
**Fix**: Persist events to DB before broadcasting

---

### Limitation 4: No Transaction Timeout
**Issue**: Transaction stays in "processing" forever if gateway doesn't respond  
**Impact**: Orphaned transactions  
**Fix**: Background job to timeout old processing transactions

---

### Limitation 5: Mutex Only Works in Single Node
**Issue**: ETS is local to one Erlang node  
**Impact**: In multi-node deployment, locks don't work across nodes  
**Fix**: Use Redis or Postgres advisory locks for true distributed mutex

---

### Limitation 6: No Currency Conversion
**Issue**: Accepts "USD" but all limits are in INR  
**Impact**: USD transactions might bypass limits incorrectly  
**Fix**: Exchange rate service + convert to base currency (INR) for limit checks

---

### Limitation 7: Compliance Threshold is Hardcoded
**Issue**: ₹200,000 threshold is in code  
**Impact**: Can't change without deployment  
**Fix**: Store in database config table, reload without restart

---

## Performance Considerations

### What I Optimized:
1. **Database indexes** on frequently queried fields:
   - `transactions.idempotency_key` (unique index)
   - `transactions.merchant_id` (for velocity checks)
   - `transactions.inserted_at` (for time-based queries)

2. **ETS read concurrency** for lock lookups

3. **Short-circuit validation** - don't run all layers if one fails

### What I Didn't Optimize (but should):
1. **N+1 queries** - Entity validator does separate queries for merchant, payment method
2. **Idempotency cache cleanup** - No job to delete expired entries
3. **Lock cleanup** - Dead locks accumulate in ETS

---

## Testing Strategy

### What I Tested:
- Schema validation edge cases
- Entity validation with different merchant states  
- KYC backward compatibility (legacy "verified" accepted)

### What I Didn't Test (priority for next sprint):
- Full integration tests for all 10 test cases
- Race condition prevention with mutex
- Event retry logic with failures
- Idempotency conflict detection
- Velocity rate limiting under load

---

## Conclusion

This implementation prioritizes **correctness** over **performance**, and **explainability** over **cleverness**. 

Every decision was driven by:
1. **Spec requirements** (explicit and implicit)
2. **Production readiness** (even in simulation)
3. **Maintainability** (clear code > clever code)

The validation pipeline is deterministic, the state machine prevents invalid transitions, and the event system gracefully handles failures.

**Total lines of code**: ~1,500 LOC (including tests and docs)  
**Total files**: 30+ files  
**Estimated coverage**: 70% of requirements implemented, 90% of critical path covered

---

**Last updated**: 2026-02-09  
**Author**: AI-Assisted Implementation  
**Review status**: Ready for live walkthrough
