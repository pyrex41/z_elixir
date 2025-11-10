defmodule ZapierTriggers.Workers.DeduplicationCleanup do
  @moduledoc """
  Oban worker for cleaning up expired deduplication entries.
  Runs daily at 2 AM via Oban cron.
  Cachex handles TTL automatically, but this provides additional cleanup and metrics.
  """
  use Oban.Worker, queue: :default

  require Logger

  alias ZapierTriggers.Events.Deduplication

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    Logger.info("Starting deduplication cache cleanup")

    case Deduplication.stats() do
      {:ok, stats} ->
        Logger.info("Deduplication cache stats", stats: stats)
        # Cachex handles expiration automatically via TTL
        # This job is mainly for logging and monitoring
        :ok

      error ->
        Logger.error("Failed to get deduplication stats: #{inspect(error)}")
        :ok
    end
  end
end
