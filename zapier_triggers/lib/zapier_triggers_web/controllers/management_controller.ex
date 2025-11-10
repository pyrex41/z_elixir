defmodule ZapierTriggersWeb.ManagementController do
  use ZapierTriggersWeb, :controller
  require Logger

  import Ecto.Query
  alias ZapierTriggers.Repo
  alias ZapierTriggers.Events.{Event, EventDelivery}
  alias ZapierTriggers.Organizations.Organization

  @doc """
  Lists events in the inbox with their delivery status.
  GET /api/inbox?status=pending&limit=100&offset=0

  Query params:
  - status: filter by delivery status (pending, delivered, failed, dead_letter)
  - limit: max results to return (default 100, max 1000)
  - offset: pagination offset (default 0)
  """
  def inbox(conn, params) do
    organization = conn.assigns.current_organization

    status = params["status"]
    limit = parse_int(params["limit"], 100, 1000)
    offset = parse_int(params["offset"], 0, nil)

    query =
      from e in Event,
        where: e.organization_id == ^organization.id,
        join: d in EventDelivery,
        on: d.event_id == e.id,
        order_by: [desc: e.inserted_at],
        select: %{
          id: e.id,
          type: e.type,
          dedup_id: e.dedup_id,
          payload: e.payload,
          status: d.status,
          attempts: d.attempts,
          response_status: d.response_status,
          last_error: d.last_error,
          created_at: e.inserted_at,
          updated_at: d.updated_at
        }

    query =
      if status do
        where(query, [_e, d], d.status == ^status)
      else
        query
      end

    total = Repo.aggregate(query, :count)

    events =
      query
      |> limit(^limit)
      |> offset(^offset)
      |> Repo.all()

    conn
    |> json(%{
      events: events,
      pagination: %{
        total: total,
        limit: limit,
        offset: offset,
        has_more: offset + limit < total
      }
    })
  end

  @doc """
  Acknowledges an event delivery (manual confirmation).
  POST /api/ack/:event_id

  This marks a failed/pending delivery as delivered if the webhook
  was actually successful but the system couldn't verify it.
  """
  def ack(conn, %{"event_id" => event_id}) do
    organization = conn.assigns.current_organization

    with {:ok, event} <- fetch_organization_event(organization, event_id),
         {:ok, delivery} <- fetch_delivery(event),
         {:ok, updated_delivery} <- acknowledge_delivery(delivery) do

      Logger.info("Event manually acknowledged", event_id: event_id, organization_id: organization.id)

      conn
      |> json(%{
        id: event.id,
        status: updated_delivery.status,
        acknowledged_at: updated_delivery.updated_at,
        message: "Event delivery acknowledged successfully"
      })
    else
      {:error, :event_not_found} ->
        conn
        |> put_status(:not_found)
        |> json(%{error: "Event not found"})

      {:error, :already_delivered} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "Event already marked as delivered"})

      {:error, changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "Failed to acknowledge event", details: format_changeset_errors(changeset)})
    end
  end

  @doc """
  Configures the webhook URL for the organization.
  POST /api/webhook/config
  Body: { "webhook_url": "https://example.com/webhook" }
  """
  def configure_webhook(conn, %{"webhook_url" => webhook_url}) do
    organization = conn.assigns.current_organization

    changeset = Organization.changeset(organization, %{webhook_url: webhook_url})

    case Repo.update(changeset) do
      {:ok, updated_org} ->
        Logger.info("Webhook URL configured", organization_id: updated_org.id)

        conn
        |> json(%{
          organization_id: updated_org.id,
          webhook_url: updated_org.webhook_url,
          updated_at: updated_org.updated_at,
          message: "Webhook URL configured successfully"
        })

      {:error, changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "Failed to configure webhook URL", details: format_changeset_errors(changeset)})
    end
  end

  def configure_webhook(conn, _params) do
    conn
    |> put_status(:bad_request)
    |> json(%{error: "Missing webhook_url parameter"})
  end

  # Private helpers

  defp parse_int(nil, default, _max), do: default
  defp parse_int(value, default, max) when is_binary(value) do
    case Integer.parse(value) do
      {int, _} when is_integer(max) -> min(int, max)
      {int, _} -> int
      :error -> default
    end
  end
  defp parse_int(value, _default, max) when is_integer(value) and is_integer(max), do: min(value, max)
  defp parse_int(value, _default, _max) when is_integer(value), do: value
  defp parse_int(_value, default, _max), do: default

  defp fetch_organization_event(organization, event_id) do
    case Repo.get_by(Event, id: event_id, organization_id: organization.id) do
      nil -> {:error, :event_not_found}
      event -> {:ok, event}
    end
  end

  defp fetch_delivery(event) do
    case Repo.one(from d in EventDelivery, where: d.event_id == ^event.id) do
      nil -> {:error, :event_not_found}
      delivery -> {:ok, delivery}
    end
  end

  defp acknowledge_delivery(delivery) do
    if delivery.status == "delivered" do
      {:error, :already_delivered}
    else
      delivery
      |> EventDelivery.update_status_changeset("delivered", 200, "Manually acknowledged")
      |> Repo.update()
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
