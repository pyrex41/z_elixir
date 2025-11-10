defmodule ZapierTriggersWeb.ApiKeyController do
  use ZapierTriggersWeb, :controller
  require Logger

  alias ZapierTriggers.Repo
  alias ZapierTriggers.Organizations.Organization

  @doc """
  Generates a new API key for an organization.
  POST /api/keys/generate
  Body: { "organization_name": "My Organization", "tier": "free" }
  """
  def generate(conn, params) do
    organization_name = Map.get(params, "organization_name", "Default Organization")
    tier = Map.get(params, "tier", "free")

    # Generate a secure random API key
    {_prefix, api_key} = generate_api_key()

    # Create the organization with the API key
    changeset = Organization.changeset(%Organization{}, %{
      name: organization_name,
      api_key: api_key,
      tier: tier,
      rate_limit_per_minute: rate_limit_for_tier(tier)
    })

    case Repo.insert(changeset) do
      {:ok, organization} ->
        Logger.info("Generated new API key for organization #{organization.id}")

        conn
        |> put_status(:created)
        |> json(%{
          organization_id: organization.id,
          organization_name: organization.name,
          api_key: api_key,
          tier: organization.tier,
          rate_limit_per_minute: organization.rate_limit_per_minute,
          created_at: organization.inserted_at,
          warning: "Store this API key securely. It will not be shown again."
        })

      {:error, changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{
          error: "Failed to create organization",
          details: format_changeset_errors(changeset)
        })
    end
  end

  @doc """
  Rotates the API key for the authenticated organization.
  POST /api/keys/rotate
  Requires authentication via X-API-Key header.
  """
  def rotate(conn, _params) do
    organization = conn.assigns.current_organization

    # Generate a new API key
    {_prefix, new_api_key} = generate_api_key()

    # Update the organization with the new key
    changeset = Organization.changeset(organization, %{api_key: new_api_key})

    case Repo.update(changeset) do
      {:ok, updated_org} ->
        Logger.info("Rotated API key for organization #{updated_org.id}")

        conn
        |> json(%{
          organization_id: updated_org.id,
          organization_name: updated_org.name,
          api_key: new_api_key,
          rotated_at: updated_org.updated_at,
          warning: "Your old API key has been invalidated. Update your applications with this new key."
        })

      {:error, changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{
          error: "Failed to rotate API key",
          details: format_changeset_errors(changeset)
        })
    end
  end

  @doc """
  Lists metadata about the authenticated organization's API keys.
  GET /api/keys
  Requires authentication via X-API-Key header.
  """
  def index(conn, _params) do
    organization = conn.assigns.current_organization

    conn
    |> json(%{
      organization_id: organization.id,
      organization_name: organization.name,
      tier: organization.tier,
      rate_limit_per_minute: organization.rate_limit_per_minute,
      webhook_url: organization.webhook_url,
      created_at: organization.inserted_at,
      updated_at: organization.updated_at,
      note: "API key is not displayed for security reasons. Use /api/keys/rotate to generate a new one."
    })
  end

  # Private helpers

  defp generate_api_key do
    # Determine environment prefix
    env = config_env()
    prefix = if env == :prod, do: "zap_live_", else: "zap_test_"

    # Generate 32 bytes of random data and encode as base64
    random_bytes = :crypto.strong_rand_bytes(32)
    encoded = Base.encode64(random_bytes, padding: false)

    # Combine prefix with encoded random bytes
    api_key = prefix <> encoded

    {prefix, api_key}
  end

  defp rate_limit_for_tier("free"), do: 100
  defp rate_limit_for_tier("pro"), do: 1_000
  defp rate_limit_for_tier("business"), do: 10_000
  defp rate_limit_for_tier("enterprise"), do: 100_000
  defp rate_limit_for_tier(_), do: 100

  defp format_changeset_errors(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", to_string(value))
      end)
    end)
  end

  defp config_env do
    Application.get_env(:zapier_triggers, :environment, :dev)
  end
end
