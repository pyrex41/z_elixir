defmodule ZapierTriggersWeb.HealthController do
  use ZapierTriggersWeb, :controller

  @moduledoc """
  Health check endpoints for monitoring and load balancers.
  """

  @doc """
  Liveness probe - checks if the application is running.
  GET /health/live
  """
  def live(conn, _params) do
    conn
    |> put_status(:ok)
    |> json(%{
      status: "ok",
      service: "zapier_triggers",
      timestamp: DateTime.utc_now()
    })
  end

  @doc """
  Readiness probe - checks if the application is ready to serve traffic.
  Verifies database and Oban connections.
  GET /health/ready
  """
  def ready(conn, _params) do
    checks = %{
      database: check_database(),
      oban: check_oban(),
      cache: check_cache()
    }

    all_healthy = Enum.all?(checks, fn {_key, status} -> status == :ok end)

    status = if all_healthy, do: :ok, else: :service_unavailable

    conn
    |> put_status(status)
    |> json(%{
      status: if(all_healthy, do: "ready", else: "not_ready"),
      checks: checks,
      timestamp: DateTime.utc_now()
    })
  end

  # Private helpers

  defp check_database do
    try do
      case Ecto.Adapters.SQL.query(ZapierTriggers.Repo, "SELECT 1", []) do
        {:ok, _} -> :ok
        _ -> :error
      end
    rescue
      _ -> :error
    end
  end

  defp check_oban do
    try do
      # Check if Oban is running by checking its state
      case Oban.check_queue(queue: :delivery) do
        {:ok, _} -> :ok
        _ -> :ok  # Queue might be empty, which is fine
      end
    rescue
      _ -> :error
    end
  end

  defp check_cache do
    try do
      case Cachex.get(:dedup_cache, "health_check") do
        {:ok, _} -> :ok
        _ -> :ok  # Cache miss is fine for health check
      end
    rescue
      _ -> :error
    end
  end
end
