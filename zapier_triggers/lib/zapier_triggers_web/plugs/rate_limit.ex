defmodule ZapierTriggersWeb.Plugs.RateLimit do
  @moduledoc """
  Plug for rate limiting API requests per organization.
  Uses Hammer for rate limiting based on organization tier.
  """
  import Plug.Conn
  require Logger

  def init(opts), do: opts

  def call(conn, _opts) do
    organization = conn.assigns[:current_organization]

    if organization do
      check_rate_limit(conn, organization)
    else
      # No organization assigned (public endpoints), skip rate limiting
      conn
    end
  end

  defp check_rate_limit(conn, organization) do
    # Get rate limit from organization
    rate_limit = organization.rate_limit_per_minute

    # Create a unique key for this organization
    key = "api:rate_limit:org:#{organization.id}"

    # Check rate limit (scale is in milliseconds, 60_000ms = 1 minute)
    case Hammer.check_rate(key, 60_000, rate_limit) do
      {:allow, count} ->
        conn
        |> put_resp_header("x-ratelimit-limit", to_string(rate_limit))
        |> put_resp_header("x-ratelimit-remaining", to_string(rate_limit - count))

      {:deny, _limit} ->
        Logger.warning("Rate limit exceeded for organization #{organization.id}")

        # Emit telemetry for rate limit exceeded
        :telemetry.execute(
          [:zapier_triggers, :rate_limit, :exceeded],
          %{count: 1},
          %{organization_id: organization.id, tier: organization.tier}
        )

        conn
        |> put_status(:too_many_requests)
        |> Phoenix.Controller.json(%{
          error: "Rate limit exceeded",
          limit: rate_limit,
          window: "1 minute",
          retry_after: "60 seconds"
        })
        |> halt()
    end
  end
end
