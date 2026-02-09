defmodule IsupayX.Validation.EntityValidator do
  @moduledoc """
  Layer 2: Entity Validation
  
  Validates:
  - Merchant exists
  - Merchant is active
  - KYC status is approved (handle legacy + new enum values)
  - Payment method exists and is active
  - Merchant has payment method association active
  
  Returns HTTP 403 on failure.
  """

  alias IsupayX.Payments
  alias IsupayX.Payments.{Merchant, PaymentMethod}

  def validate(params, context) do
    errors = []
    |> validate_merchant(context)
    |> validate_payment_method(params)
    |> validate_merchant_payment_method(params, context)

    case errors do
      [] -> {:ok, enrich_params(params, context)}
      _ -> {:error, build_error_response(errors)}
    end
  end

  defp validate_merchant(errors, %{merchant: merchant}) do
    errors
    |> check_merchant_active(merchant)
    |> check_merchant_kyc(merchant)
  end
  defp validate_merchant(errors, _), do: [
    %{field: "merchant", rule: "exists", message: "Merchant not found"} | errors
  ]

  defp check_merchant_active(errors, merchant) do
    if Merchant.active?(merchant) do
      errors
    else
      [%{
        field: "merchant",
        rule: "active",
        message: "Merchant is not active (status: #{merchant.onboarding_status})"
      } | errors]
    end
  end

  defp check_merchant_kyc(errors, merchant) do
    if Merchant.kyc_approved?(merchant) do
      errors
    else
      [%{
        field: "merchant",
        rule: "kyc",
        message: "Merchant KYC is not approved (status: #{merchant.kyc_status})"
      } | errors]
    end
  end

  defp validate_payment_method(errors, %{"payment_method" => code}) do
    case Payments.get_active_payment_method(code) do
      %PaymentMethod{} = payment_method ->
        errors
      
      nil ->
        [%{
          field: "payment_method",
          rule: "exists_or_active",
          message: "Payment method '#{code}' not found or not active"
        } | errors]
    end
  end
  defp validate_payment_method(errors, _), do: errors

  defp validate_merchant_payment_method(errors, %{"payment_method" => code}, %{merchant: merchant}) do
    payment_method = Payments.get_payment_method_by_code(code)
    
    if payment_method && Payments.merchant_has_payment_method?(merchant.id, payment_method.id) do
      errors
    else
      [%{
        field: "payment_method",
        rule: "merchant_association",
        message: "Merchant does not have '#{code}' payment method enabled"
      } | errors]
    end
  end
  defp validate_merchant_payment_method(errors, _, _), do: errors

  defp enrich_params(params, %{merchant: merchant}) do
    payment_method = Payments.get_payment_method_by_code(params["payment_method"])
    
    params
    |> Map.put(:merchant, merchant)
    |> Map.put(:payment_method, payment_method)
  end

  defp build_error_response(errors) do
    # Use last error because errors are prepended, so first error added is last in list
    # This ensures merchant checks (active, KYC) take precedence over payment method checks
    primary_error = List.last(errors)
    
    %{
      http_status: 403,
      success: false,
      error: %{
        code: error_code(primary_error),
        message: error_message(primary_error),
        layer: "entity",
        details: Enum.reverse(errors)
      }
    }
  end

  defp error_code(%{rule: "exists"}), do: "ENTITY_MERCHANT_NOT_FOUND"
  defp error_code(%{rule: "active"}), do: "ENTITY_MERCHANT_INACTIVE"
  defp error_code(%{rule: "kyc"}), do: "ENTITY_MERCHANT_KYC_INVALID"
  defp error_code(%{rule: "exists_or_active"}), do: "ENTITY_PAYMENT_METHOD_INVALID"
  defp error_code(%{rule: "merchant_association"}), do: "ENTITY_PAYMENT_METHOD_NOT_ENABLED"
  defp error_code(_), do: "ENTITY_VALIDATION_ERROR"

  defp error_message(%{message: message}), do: message
  defp error_message(_), do: "Entity validation failed"
end
