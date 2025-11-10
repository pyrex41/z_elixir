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

  @cache_ttl :timer.minutes(5)

  defp authenticate_api_key(conn, api_key) do
    # Hash the API key using the same fast hash function
    api_key_hash = Organization.hash_api_key_fast(api_key)

    # Try to get org_id from cache first
    cache_key = "auth:#{api_key_hash}"

    case Cachex.get(:auth_cache, cache_key) do
      {:ok, org_id} when not is_nil(org_id) ->
        # Cache hit! Load org by primary key (very fast)
        case Repo.get(Organization, org_id) do
          %Organization{} = org ->
            conn
            |> assign(:current_organization, org)
            |> put_private(:organization_id, org.id)

          nil ->
            # Org was deleted, clear cache and fail
            Cachex.del(:auth_cache, cache_key)
            unauthorized(conn)
        end

      _ ->
        # Cache miss - do the lookup and cache the result
        case Repo.get_by(Organization, api_key_hash: api_key_hash) do
          %Organization{} = org ->
            # Cache the org_id for future requests
            Cachex.put(:auth_cache, cache_key, org.id, ttl: @cache_ttl)

            conn
            |> assign(:current_organization, org)
            |> put_private(:organization_id, org.id)

          nil ->
            unauthorized(conn)
        end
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
