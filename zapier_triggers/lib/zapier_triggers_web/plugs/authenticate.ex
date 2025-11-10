defmodule ZapierTriggersWeb.Plugs.Authenticate do
  @moduledoc """
  Plug for authenticating API requests using API keys.
  Extracts the X-API-Key header, verifies it against hashed keys in the database,
  and stores the authenticated organization in the connection assigns.
  """
  import Plug.Conn
  require Logger

  alias ZapierTriggers.Repo
  alias ZapierTriggers.Organizations.Organization

  def init(opts), do: opts

  def call(conn, _opts) do
    case get_req_header(conn, "x-api-key") do
      [api_key] when is_binary(api_key) and byte_size(api_key) > 0 ->
        authenticate_api_key(conn, api_key)

      _ ->
        conn
        |> put_status(:unauthorized)
        |> Phoenix.Controller.json(%{error: "Missing or invalid X-API-Key header"})
        |> halt()
    end
  end

  defp authenticate_api_key(conn, api_key) do
    # Extract the hash portion from the API key for lookup
    # API keys are in format: zap_live_<hash> or zap_test_<hash>
    hash_key = extract_hash_key(api_key)

    case Repo.get_by(Organization, api_key_hash: hash_key) do
      %Organization{} = org ->
        # Verify the full API key against the stored hash
        if Organization.verify_api_key(org, api_key) do
          conn
          |> assign(:current_organization, org)
          |> put_private(:organization_id, org.id)
        else
          unauthorized(conn)
        end

      nil ->
        # Check if any organization has this API key (slower fallback)
        case authenticate_by_verification(api_key) do
          {:ok, org} ->
            conn
            |> assign(:current_organization, org)
            |> put_private(:organization_id, org.id)

          :error ->
            unauthorized(conn)
        end
    end
  end

  defp extract_hash_key(api_key) do
    # For now, we'll use the API key directly as the lookup key
    # When we implement key generation, we'll hash it properly
    api_key
  end

  defp authenticate_by_verification(api_key) do
    # Fallback: try to verify against all organizations
    # This is slower but handles cases where the hash doesn't match
    case Repo.all(Organization) do
      [] ->
        :error

      orgs ->
        Enum.find_value(orgs, :error, fn org ->
          if Organization.verify_api_key(org, api_key) do
            {:ok, org}
          else
            false
          end
        end)
    end
  end

  defp unauthorized(conn) do
    Logger.warning("Authentication failed for API key")

    conn
    |> put_status(:unauthorized)
    |> Phoenix.Controller.json(%{error: "Invalid API key"})
    |> halt()
  end
end
