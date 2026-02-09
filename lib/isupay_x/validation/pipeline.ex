defmodule IsupayX.Validation.Pipeline do
  @moduledoc """
  5-layer validation pipeline for transaction creation.
  
  Layers execute in order:
  1. Schema Validation (HTTP 400)
  2. Entity Validation (HTTP 403)
  3. Business Rule Validation (HTTP 422)
  4. Compliance Validation (HTTP 201 with flags)
  5. Risk Validation (HTTP 429)
  
  Pipeline short-circuits on first failure.
  """

  alias IsupayX.Validation.{SchemaValidator, EntityValidator, BusinessRuleValidator, ComplianceValidator, RiskValidator}

  @doc """
  Run the validation pipeline.
  Returns {:ok, validated_data} or {:error, error_response}.
  """
  def validate(params, context \\ %{}) do
    with {:ok, data} <- SchemaValidator.validate(params),
         {:ok, data} <- EntityValidator.validate(data, context),
         {:ok, data} <- BusinessRuleValidator.validate(data, context),
         {:ok, data} <- ComplianceValidator.validate(data, context),
         {:ok, data} <- RiskValidator.validate(data, context) do
      {:ok, data}
    else
      {:error, _error} = error -> error
    end
  end
end
