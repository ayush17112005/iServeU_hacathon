defmodule IsupayX.Validation.SchemaValidator do
  @moduledoc """
  Layer 1: Schema Validation
  
  Validates:
  - Required fields
  - Data types
  - Formats (email, phone)
  - Amount > 0
  
  Returns HTTP 400 on failure.
  """

  @required_fields ~w(amount currency payment_method reference_id customer)
  @valid_currencies ~w(INR USD)
  @valid_payment_methods ~w(upi credit_card debit_card netbanking)

  def validate(params) do
    errors = []
    |> validate_required_fields(params)
    |> validate_types(params)
    |> validate_formats(params)
    |> validate_amount(params)

    case errors do
      [] -> {:ok, params}
      _ -> {:error, build_error_response(errors)}
    end
  end

  defp validate_required_fields(errors, params) do
    Enum.reduce(@required_fields, errors, fn field, acc ->
      if Map.has_key?(params, field) do
        acc
      else
        [%{
          field: field,
          rule: "required",
          message: "is required"
        } | acc]
      end
    end)
  end

  defp validate_types(errors, params) do
    errors
    |> validate_amount_type(params)
    |> validate_currency_type(params)
    |> validate_payment_method_type(params)
    |> validate_customer_type(params)
  end

  defp validate_amount_type(errors, %{"amount" => amount}) when is_number(amount), do: errors
  defp validate_amount_type(errors, %{"amount" => _}), do: [
    %{field: "amount", rule: "type", message: "must be a number"} | errors
  ]
  defp validate_amount_type(errors, _), do: errors

  defp validate_currency_type(errors, %{"currency" => currency}) when is_binary(currency), do: errors
  defp validate_currency_type(errors, %{"currency" => _}), do: [
    %{field: "currency", rule: "type", message: "must be a string"} | errors
  ]
  defp validate_currency_type(errors, _), do: errors

  defp validate_payment_method_type(errors, %{"payment_method" => pm}) when is_binary(pm), do: errors
  defp validate_payment_method_type(errors, %{"payment_method" => _}), do: [
    %{field: "payment_method", rule: "type", message: "must be a string"} | errors
  ]
  defp validate_payment_method_type(errors, _), do: errors

  defp validate_customer_type(errors, %{"customer" => customer}) when is_map(customer), do: errors
  defp validate_customer_type(errors, %{"customer" => _}), do: [
    %{field: "customer", rule: "type", message: "must be an object"} | errors
  ]
  defp validate_customer_type(errors, _), do: errors

  defp validate_formats(errors, params) do
    errors
    |> validate_currency_format(params)
    |> validate_payment_method_format(params)
    |> validate_email_format(params)
    |> validate_phone_format(params)
  end

  defp validate_currency_format(errors, %{"currency" => currency}) do
    if currency in @valid_currencies do
      errors
    else
      [%{
        field: "currency",
        rule: "format",
        message: "must be one of: #{Enum.join(@valid_currencies, ", ")}"
      } | errors]
    end
  end
  defp validate_currency_format(errors, _), do: errors

  defp validate_payment_method_format(errors, %{"payment_method" => pm}) do
    if pm in @valid_payment_methods do
      errors
    else
      [%{
        field: "payment_method",
        rule: "format",
        message: "must be one of: #{Enum.join(@valid_payment_methods, ", ")}"
      } | errors]
    end
  end
  defp validate_payment_method_format(errors, _), do: errors

  defp validate_email_format(errors, %{"customer" => %{"email" => email}}) when is_binary(email) do
    if String.match?(email, ~r/^[^\s]+@[^\s]+\.[^\s]+$/) do
      errors
    else
      [%{
        field: "customer.email",
        rule: "format",
        message: "must be a valid email address"
      } | errors]
    end
  end
  defp validate_email_format(errors, _), do: errors

  defp validate_phone_format(errors, %{"customer" => %{"phone" => phone}}) when is_binary(phone) do
    # Accept format: +91XXXXXXXXXX or similar
    if String.match?(phone, ~r/^\+\d{10,15}$/) do
      errors
    else
      [%{
        field: "customer.phone",
        rule: "format",
        message: "must be a valid phone number starting with + and country code"
      } | errors]
    end
  end
  defp validate_phone_format(errors, _), do: errors

  defp validate_amount(errors, %{"amount" => amount}) when is_number(amount) do
    if amount > 0 do
      errors
    else
      [%{
        field: "amount",
        rule: "positive",
        message: "must be greater than 0"
      } | errors]
    end
  end
  defp validate_amount(errors, _), do: errors

  defp build_error_response(errors) do
    # Find the first error to use as the main error
    first_error = List.first(errors)
    
    %{
      http_status: 400,
      success: false,
      error: %{
        code: error_code(first_error),
        message: error_message(first_error),
        layer: "schema",
        details: Enum.reverse(errors)
      }
    }
  end

  defp error_code(%{field: field, rule: "required"}), do: "SCHEMA_MISSING_FIELD"
  defp error_code(%{field: "amount", rule: "positive"}), do: "SCHEMA_INVALID_AMOUNT"
  defp error_code(%{field: field, rule: "type"}), do: "SCHEMA_INVALID_TYPE"
  defp error_code(%{field: field, rule: "format"}), do: "SCHEMA_INVALID_FORMAT"
  defp error_code(_), do: "SCHEMA_VALIDATION_ERROR"

  defp error_message(%{field: field, rule: "required"}), do: "Required field '#{field}' is missing"
  defp error_message(%{field: "amount", rule: "positive"}), do: "Amount must be greater than 0"
  defp error_message(%{field: field, message: message}), do: "Field '#{field}' #{message}"
  defp error_message(_), do: "Schema validation failed"
end
