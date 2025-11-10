defmodule ZapierTriggersWeb.EventController do
  use ZapierTriggersWeb, :controller
  require Logger

  alias ZapierTriggers.Repo
  alias ZapierTriggers.Events.{Event, EventDelivery, Deduplication}

  @max_payload_bytes 256 * 1024  # 256KB

  @doc """
  Creates a new event and queues it for delivery.
  POST /api/events
  Body: {
    "type": "user.created",
    "dedup_id": "optional-unique-id",
    "payload": { ... arbitrary JSON ... }
  }
  Requires authentication via X-API-Key header.
  """
  def create(conn, params) do
    organization = conn.assigns.current_organization

    with :ok <- validate_payload_size(params),
         :ok <- check_deduplication(params["dedup_id"]),
         {:ok, event} <- create_event(organization, params),
         {:ok, _delivery} <- create_delivery(event),
         {:ok, _job} <- queue_delivery(event) do

      Logger.info("Event created", event_id: event.id, organization_id: organization.id, type: params["type"])

      # Emit telemetry event
      :telemetry.execute(
        [:zapier_triggers, :events, :created],
        %{count: 1},
        %{organization_id: organization.id}
      )

      conn
      |> put_status(:created)
      |> json(%{
        id: event.id,
        type: event.type,
        organization_id: organization.id,
        created_at: event.inserted_at,
        status: "queued"
      })
    else
      {:error, :payload_too_large} ->
        conn
        |> put_status(:request_entity_too_large)
        |> json(%{error: "Payload exceeds maximum size of 256KB"})

      {:error, :duplicate} ->
        # Emit telemetry event for duplicate
        :telemetry.execute(
          [:zapier_triggers, :events, :duplicate],
          %{count: 1},
          %{organization_id: organization.id}
        )

        conn
        |> put_status(:conflict)
        |> json(%{error: "Duplicate event detected within 24-hour window", dedup_id: params["dedup_id"]})

      {:error, :no_webhook_url} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "Organization has no webhook URL configured. Use POST /api/webhook/config to set one."})

      {:error, changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "Failed to create event", details: format_changeset_errors(changeset)})

      error ->
        Logger.error("Failed to create event: #{inspect(error)}")

        conn
        |> put_status(:internal_server_error)
        |> json(%{error: "Internal server error"})
    end
  end

  # Private helpers

  defp validate_payload_size(params) do
    # Estimate JSON size
    json_size = params |> Jason.encode!() |> byte_size()

    if json_size > @max_payload_bytes do
      {:error, :payload_too_large}
    else
      :ok
    end
  end

  defp check_deduplication(dedup_id) do
    Deduplication.check_duplicate(dedup_id)
  end

  defp create_event(organization, params) do
    attrs = %{
      type: params["type"],
      dedup_id: params["dedup_id"],
      payload: params["payload"] || %{},
      organization_id: organization.id
    }

    %Event{}
    |> Event.changeset(attrs)
    |> Repo.insert()
  end

  defp create_delivery(event) do
    attrs = %{
      event_id: event.id,
      status: "pending",
      attempts: 0
    }

    %EventDelivery{}
    |> EventDelivery.changeset(attrs)
    |> Repo.insert()
  end

  defp queue_delivery(event) do
    # Preload organization to check webhook_url
    event = Repo.preload(event, :organization)

    if event.organization.webhook_url do
      # Queue the delivery job with Oban
      %{event_id: event.id}
      |> ZapierTriggers.Workers.DeliveryWorker.new()
      |> Oban.insert()
    else
      {:error, :no_webhook_url}
    end
  end

  defp format_changeset_errors(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", to_string(value))
      end)
    end)
  end
end
