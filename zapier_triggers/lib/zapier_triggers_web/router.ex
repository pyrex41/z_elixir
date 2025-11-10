defmodule ZapierTriggersWeb.Router do
  use ZapierTriggersWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
    plug CORSPlug, origin: "*"
    plug OpenApiSpex.Plug.PutApiSpec, module: ZapierTriggersWeb.ApiSpec
  end

  pipeline :authenticated do
    plug ZapierTriggersWeb.Plugs.Authenticate
    plug ZapierTriggersWeb.Plugs.RateLimit
  end

  # Health check endpoints (no auth required)
  scope "/health", ZapierTriggersWeb do
    pipe_through :api

    get "/live", HealthController, :live
    get "/ready", HealthController, :ready
  end

  # OpenAPI/Swagger documentation (no auth required)
  scope "/api" do
    pipe_through :api

    get "/openapi", OpenApiSpex.Plug.RenderSpec, []
  end

  scope "/api/docs" do
    pipe_through :api

    get "/", OpenApiSpex.Plug.SwaggerUI, path: "/api/openapi"
  end

  scope "/api", ZapierTriggersWeb do
    pipe_through :api

    # Public routes - no authentication required
    post "/keys/generate", ApiKeyController, :generate

    # Authenticated routes - require X-API-Key header
    scope "/" do
      pipe_through :authenticated

      # API key management
      get "/keys", ApiKeyController, :index
      post "/keys/rotate", ApiKeyController, :rotate

      # Event ingestion
      post "/events", EventController, :create

      # Management endpoints
      get "/inbox", ManagementController, :inbox
      post "/ack/:event_id", ManagementController, :ack
      post "/webhook/config", ManagementController, :configure_webhook
    end
  end

  # Enable LiveDashboard in development
  if Application.compile_env(:zapier_triggers, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through [:fetch_session, :protect_from_forgery]

      live_dashboard "/dashboard", metrics: ZapierTriggersWeb.Telemetry
    end
  end
end
