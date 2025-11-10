defmodule ZapierTriggers.Workers.DeliveryWorker do
  @moduledoc """
  Oban worker for delivering events to webhook URLs.
  Implements exponential backoff with up to 5 retry attempts.
  Failed deliveries after max attempts are moved to Dead Letter Queue.
  """
  use Oban.Worker,
    queue: :delivery,
    max_attempts: 5,
    priority: 1

  require Logger
  import Ecto.Query

  alias ZapierTriggers.Repo
  alias ZapierTriggers.Events.{Event, EventDelivery}

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"event_id" => event_id}, attempt: attempt}) do
    Logger.metadata(event_id: event_id)
    start_time = System.monotonic_time()

    result = with {:ok, event} <- fetch_event(event_id),
         {:ok, delivery} <- fetch_delivery(event),
         {:ok, webhook_url} <- get_webhook_url(event),
         {:ok, response} <- send_webhook(webhook_url, event) do

      # Success - update delivery status
      update_delivery_success(delivery, response.status_code)
      Logger.info("Event delivered successfully", status: response.status_code, attempt: attempt)

      # Emit success telemetry
      duration = System.monotonic_time() - start_time
      :telemetry.execute(
        [:zapier_triggers, :deliveries, :success],
        %{count: 1},
        %{organization_id: event.organization.id}
      )
      :telemetry.execute(
        [:zapier_triggers, :deliveries, :duration],
        %{duration: duration},
        %{organization_id: event.organization.id}
      )

      :ok
    else
      {:error, :event_not_found} ->
        Logger.error("Event not found: #{event_id}")
        {:cancel, "Event not found"}

      {:error, :no_webhook_url} ->
        Logger.error("No webhook URL configured for event #{event_id}")
        {:cancel, "No webhook URL configured"}

      {:error, reason, status_code} when attempt >= 5 ->
        # Max attempts reached - move to Dead Letter Queue
        Logger.error("Max delivery attempts reached", reason: reason, status: status_code)

        case fetch_event(event_id) do
          {:ok, event} ->
            # Emit dead letter telemetry
            :telemetry.execute(
              [:zapier_triggers, :deliveries, :dead_letter],
              %{count: 1},
              %{organization_id: event.organization.id}
            )

            case fetch_delivery(event) do
              {:ok, delivery} ->
                update_delivery_dead_letter(delivery, status_code, reason)
              _ -> :ok
            end
          _ -> :ok
        end

        {:cancel, "Max attempts reached - moved to Dead Letter Queue"}

      {:error, reason, status_code} ->
        # Retryable error - update attempts and let Oban retry
        Logger.warning("Delivery attempt #{attempt} failed", reason: reason, status: status_code)

        case fetch_event(event_id) do
          {:ok, event} ->
            # Emit failed delivery telemetry
            :telemetry.execute(
              [:zapier_triggers, :deliveries, :failed],
              %{count: 1},
              %{organization_id: event.organization.id}
            )

            case fetch_delivery(event) do
              {:ok, delivery} ->
                update_delivery_failed(delivery, status_code, reason)
              _ -> :ok
            end
          _ -> :ok
        end

        {:error, reason}
    end

    result
  end

  # Private helpers

  defp fetch_event(event_id) do
    case Repo.get(Event, event_id) |> Repo.preload(:organization) do
      nil -> {:error, :event_not_found}
      event -> {:ok, event}
    end
  end

  defp fetch_delivery(event) do
    case Repo.one(from d in EventDelivery, where: d.event_id == ^event.id) do
      nil ->
        # Create delivery record if it doesn't exist
        %EventDelivery{}
        |> EventDelivery.changeset(%{event_id: event.id, status: "pending"})
        |> Repo.insert()

      delivery ->
        {:ok, delivery}
    end
  end

  defp get_webhook_url(event) do
    case event.organization.webhook_url do
      nil -> {:error, :no_webhook_url}
      url -> {:ok, url}
    end
  end

  defp send_webhook(webhook_url, event) do
    headers = [
      {"Content-Type", "application/json"},
      {"User-Agent", "ZapierTriggers/1.0"},
      {"X-Event-ID", event.id},
      {"X-Event-Type", event.type}
    ]

    payload = %{
      id: event.id,
      type: event.type,
      timestamp: event.inserted_at,
      data: event.payload
    }

    json_body = Jason.encode!(payload)

    # Send HTTP POST with 30 second timeout
    case HTTPoison.post(webhook_url, json_body, headers, timeout: 30_000, recv_timeout: 30_000) do
      {:ok, %HTTPoison.Response{status_code: status}} when status >= 200 and status < 300 ->
        {:ok, %{status_code: status}}

      {:ok, %HTTPoison.Response{status_code: status, body: body}} ->
        {:error, "HTTP #{status}: #{body}", status}

      {:error, %HTTPoison.Error{reason: reason}} ->
        {:error, "HTTP request failed: #{inspect(reason)}", nil}
    end
  end

  defp update_delivery_success(delivery, status_code) do
    delivery
    |> EventDelivery.update_status_changeset("delivered", status_code, nil)
    |> Repo.update()
  end

  defp update_delivery_failed(delivery, status_code, error) do
    delivery
    |> EventDelivery.update_status_changeset("failed", status_code, to_string(error))
    |> Repo.update()
  end

  defp update_delivery_dead_letter(delivery, status_code, error) do
    delivery
    |> EventDelivery.update_status_changeset("dead_letter", status_code, to_string(error))
    |> Repo.update()
  end
end
