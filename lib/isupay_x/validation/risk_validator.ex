defmodule IsupayX.Validation.RiskValidator do
  @moduledoc """
  Layer 5: Risk Validation
  
  Validates:
  - Velocity control: More than 10 transactions in 5 minutes
  
  Returns HTTP 429 on failure.
  """

  alias IsupayX.Payments

  @max_transactions_per_window 10
  @window_minutes 5

  def validate(params, _context) do
    merchant = params[:merchant]
    
    errors = []
    |> check_velocity(merchant)

    case errors do
      [] -> {:ok, params}
      _ -> {:error, build_error_response(errors)}
    end
  end

  defp check_velocity(errors, merchant) do
    recent_count = Payments.count_recent_transactions(merchant.id, @window_minutes)
    
    if recent_count >= @max_transactions_per_window do
      [%{
        field: "rate_limit",
        rule: "velocity",
        message: "Too many transactions (#{recent_count}) in the last #{@window_minutes} minutes. Maximum allowed: #{@max_transactions_per_window}",
        count: recent_count,
        window_minutes: @window_minutes,
        max_allowed: @max_transactions_per_window
      } | errors]
    else
      errors
    end
  end

  defp build_error_response(errors) do
    first_error = List.first(errors)
    
    %{
      http_status: 429,
      success: false,
      error: %{
        code: "RISK_VELOCITY_EXCEEDED",
        message: error_message(first_error),
        layer: "risk",
        details: Enum.reverse(errors)
      }
    }
  end

  defp error_message(%{message: message}), do: message
  defp error_message(_), do: "Risk validation failed"
end
