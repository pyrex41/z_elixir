defmodule ZapierTriggersWeb.ApiSpec do
  alias OpenApiSpex.{Info, OpenApi, Paths, Server, Components, SecurityScheme}
  alias ZapierTriggersWeb.{Endpoint, Router}
  @behaviour OpenApi

  @impl OpenApi
  def spec do
    %OpenApi{
      servers: [
        Server.from_endpoint(Endpoint)
      ],
      info: %Info{
        title: "Zapier Triggers API",
        version: "1.0.0",
        description: """
        A production-ready event ingestion and webhook delivery system.

        ## Features

        - Event ingestion with 256KB payload limit
        - Webhook delivery with automatic retries (5 attempts)
        - Rate limiting based on organization tier
        - 24-hour event deduplication
        - Dead Letter Queue for failed deliveries
        - API key authentication with rotation

        ## Authentication

        Most endpoints require authentication via the `X-API-Key` header.
        Generate an API key using `POST /api/keys/generate`.

        ## Rate Limits

        | Tier | Requests/Minute |
        |------|-----------------|
        | Free | 100 |
        | Pro | 1,000 |
        | Business | 10,000 |
        | Enterprise | 100,000 |
        """
      },
      paths: Paths.from_router(Router),
      components: %Components{
        securitySchemes: %{
          "api_key" => %SecurityScheme{
            type: "apiKey",
            name: "X-API-Key",
            in: "header",
            description: "API key for authentication. Generate using POST /api/keys/generate"
          }
        }
      }
    }
    |> OpenApiSpex.resolve_schema_modules()
  end
end
