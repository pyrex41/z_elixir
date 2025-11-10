defmodule ZapierTriggers.Events.Deduplication do
  @moduledoc """
  Handles event deduplication using Cachex with a 24-hour TTL.
  Prevents duplicate events from being processed within the deduplication window.
  """
  require Logger

  @cache_name :dedup_cache
  @ttl_hours 24
  @ttl_ms @ttl_hours * 60 * 60 * 1000

  @doc """
  Checks if a dedup_id has been seen before within the 24-hour window.
  Returns :ok if the event is new, {:error, :duplicate} if already seen.
  """
  def check_duplicate(nil), do: :ok

  def check_duplicate(dedup_id) when is_binary(dedup_id) do
    case Cachex.get(@cache_name, dedup_id) do
      {:ok, nil} ->
        # Not seen before, mark as seen
        case Cachex.put(@cache_name, dedup_id, true, ttl: @ttl_ms) do
          {:ok, true} ->
            :ok

          error ->
            Logger.error("Failed to set dedup cache: #{inspect(error)}")
            # Allow the event through if cache fails (fail open)
            :ok
        end

      {:ok, _value} ->
        # Already seen within the window
        Logger.info("Duplicate event detected: #{dedup_id}")
        {:error, :duplicate}

      error ->
        Logger.error("Failed to check dedup cache: #{inspect(error)}")
        # Allow the event through if cache fails (fail open)
        :ok
    end
  end

  @doc """
  Manually removes a dedup_id from the cache.
  Useful for testing or manual cleanup.
  """
  def clear_dedup_id(dedup_id) when is_binary(dedup_id) do
    Cachex.del(@cache_name, dedup_id)
  end

  @doc """
  Gets statistics about the deduplication cache.
  """
  def stats do
    case Cachex.stats(@cache_name) do
      {:ok, stats} -> {:ok, stats}
      error -> error
    end
  end

  @doc """
  Clears all entries from the deduplication cache.
  Use with caution - primarily for testing.
  """
  def clear_all do
    Cachex.clear(@cache_name)
  end
end
