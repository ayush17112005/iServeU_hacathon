defmodule IsupayX.Validation.BusinessRuleValidator do
  @moduledoc """
  Layer 3: Business Rule Validation
  
  Validates:
  - Amount within payment method min/max
  - Amount within per-transaction limit
  - Amount within KYC tier limit
  
  Returns HTTP 422 on failure.
  """

  alias IsupayX.Payments
  alias IsupayX.Payments.Merchant

  # Convert rupees to paise for comparison
  defp to_paise(amount), do: round(amount * 100)

  def validate(params, _context) do
    amount_paise = to_paise(params["amount"])
    
    errors = []
    |> validate_payment_method_limits(params, amount_paise)
    |> validate_per_transaction_limit(params, amount_paise)
    |> validate_kyc_tier_limit(params, amount_paise)

    case errors do
      [] -> 
        # Enrich params with amount in paise for storage
        {:ok, Map.put(params, :amount_paise, amount_paise)}
      _ -> 
        {:error, build_error_response(errors)}
    end
  end

  defp validate_payment_method_limits(errors, params, amount_paise) do
    payment_method = params[:payment_method]
    
    errors
    |> check_min_amount(payment_method, amount_paise)
    |> check_max_amount(payment_method, amount_paise)
  end

  defp check_min_amount(errors, %{min_amount: min}, amount) when amount < min do
    [%{
      field: "amount",
      rule: "min_amount",
      message: "Amount ₹#{amount / 100} is below minimum ₹#{min / 100} for this payment method",
      min: min / 100,
      provided: amount / 100
    } | errors]
  end
  defp check_min_amount(errors, _, _), do: errors

  defp check_max_amount(errors, %{max_amount: max}, amount) when amount > max do
    [%{
      field: "amount",
      rule: "max_amount",
      message: "Amount ₹#{amount / 100} exceeds maximum ₹#{max / 100} for this payment method",
      max: max / 100,
      provided: amount / 100
    } | errors]
  end
  defp check_max_amount(errors, _, _), do: errors

  defp validate_per_transaction_limit(errors, params, amount_paise) do
    merchant = params[:merchant]
    payment_method = params[:payment_method]
    
    # Get merchant-specific limit if configured
    case Payments.get_merchant_payment_method(merchant.id, payment_method.id) do
      %{per_transaction_limit: limit} when not is_nil(limit) ->
        if amount_paise > limit do
          [%{
            field: "amount",
            rule: "per_transaction_limit",
            message: "Amount ₹#{amount_paise / 100} exceeds merchant per-transaction limit ₹#{limit / 100}",
            limit: limit / 100,
            provided: amount_paise / 100
          } | errors]
        else
          errors
        end
      
      _ ->
        errors
    end
  end

  defp validate_kyc_tier_limit(errors, params, amount_paise) do
    merchant = params[:merchant]
    tier_limit = Merchant.transaction_limit(merchant)
    
    if amount_paise > tier_limit do
      [%{
        field: "amount",
        rule: "kyc_tier_limit",
        message: "Amount ₹#{amount_paise / 100} exceeds KYC #{merchant.kyc_tier} limit ₹#{tier_limit / 100}",
        tier: merchant.kyc_tier,
        limit: tier_limit / 100,
        provided: amount_paise / 100
      } | errors]
    else
      errors
    end
  end

  defp build_error_response(errors) do
    first_error = List.first(errors)
    
    %{
      http_status: 422,
      success: false,
      error: %{
        code: error_code(first_error),
        message: error_message(first_error),
        layer: "business_rule",
        details: Enum.reverse(errors)
      }
    }
  end

  defp error_code(%{rule: "min_amount"}), do: "RULE_AMOUNT_BELOW_MIN"
  defp error_code(%{rule: "max_amount"}), do: "RULE_AMOUNT_ABOVE_MAX"
  defp error_code(%{rule: "per_transaction_limit"}), do: "RULE_PER_TRANSACTION_LIMIT_EXCEEDED"
  defp error_code(%{rule: "kyc_tier_limit"}), do: "RULE_KYC_TIER_LIMIT_EXCEEDED"
  defp error_code(_), do: "RULE_VALIDATION_ERROR"

  defp error_message(%{message: message}), do: message
  defp error_message(_), do: "Business rule validation failed"
end
