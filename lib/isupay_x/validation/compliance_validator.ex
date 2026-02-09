defmodule IsupayX.Validation.ComplianceValidator do
  @moduledoc """
  Layer 4: Compliance Validation
  
  Validates compliance requirements but does NOT block transactions.
  Flags transactions for review instead.
  
  Checks:
  - Large transaction reporting threshold (₹200,000)
  
  Returns HTTP 201 with compliance_flags in metadata.
  """

  # 200,000 INR in paise
  @reporting_threshold 20_000_000

  def validate(params, _context) do
    amount_paise = params[:amount_paise]
    
    compliance_flags = []
    |> check_reporting_threshold(amount_paise)
    
    # Compliance checks never fail - they just flag
    params_with_flags = Map.put(params, :compliance_flags, compliance_flags)
    
    {:ok, params_with_flags}
  end

  defp check_reporting_threshold(flags, amount) when amount > @reporting_threshold do
    ["AMOUNT_REPORTING" | flags]
  end
  defp check_reporting_threshold(flags, _), do: flags
end
