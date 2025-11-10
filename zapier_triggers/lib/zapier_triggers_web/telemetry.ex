defmodule ZapierTriggersWeb.Telemetry do
  use Supervisor
  import Telemetry.Metrics

  def start_link(arg) do
    Supervisor.start_link(__MODULE__, arg, name: __MODULE__)
  end

  @impl true
  def init(_arg) do
    children = [
      # Telemetry poller will execute the given period measurements
      # every 10_000ms. Learn more here: https://hexdocs.pm/telemetry_metrics
      {:telemetry_poller, measurements: periodic_measurements(), period: 10_000},
      # Prometheus metrics exporter
      {TelemetryMetricsPrometheus.Core, metrics: metrics(), port: 9568}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end

  def metrics do
    [
      # Phoenix Metrics
      summary("phoenix.endpoint.start.system_time",
        unit: {:native, :millisecond}
      ),
      summary("phoenix.endpoint.stop.duration",
        unit: {:native, :millisecond}
      ),
      summary("phoenix.router_dispatch.start.system_time",
        tags: [:route],
        unit: {:native, :millisecond}
      ),
      summary("phoenix.router_dispatch.exception.duration",
        tags: [:route],
        unit: {:native, :millisecond}
      ),
      summary("phoenix.router_dispatch.stop.duration",
        tags: [:route],
        unit: {:native, :millisecond}
      ),
      summary("phoenix.socket_connected.duration",
        unit: {:native, :millisecond}
      ),
      sum("phoenix.socket_drain.count"),
      summary("phoenix.channel_joined.duration",
        unit: {:native, :millisecond}
      ),
      summary("phoenix.channel_handled_in.duration",
        tags: [:event],
        unit: {:native, :millisecond}
      ),

      # Database Metrics
      summary("zapier_triggers.repo.query.total_time",
        unit: {:native, :millisecond},
        description: "The sum of the other measurements"
      ),
      summary("zapier_triggers.repo.query.decode_time",
        unit: {:native, :millisecond},
        description: "The time spent decoding the data received from the database"
      ),
      summary("zapier_triggers.repo.query.query_time",
        unit: {:native, :millisecond},
        description: "The time spent executing the query"
      ),
      summary("zapier_triggers.repo.query.queue_time",
        unit: {:native, :millisecond},
        description: "The time spent waiting for a database connection"
      ),
      summary("zapier_triggers.repo.query.idle_time",
        unit: {:native, :millisecond},
        description:
          "The time the connection spent waiting before being checked out for the query"
      ),

      # VM Metrics
      summary("vm.memory.total", unit: {:byte, :kilobyte}),
      summary("vm.total_run_queue_lengths.total"),
      summary("vm.total_run_queue_lengths.cpu"),
      summary("vm.total_run_queue_lengths.io"),

      # Application Metrics - Events
      counter("zapier_triggers.events.created.count",
        tags: [:organization_id],
        description: "Total number of events created"
      ),
      counter("zapier_triggers.events.duplicate.count",
        tags: [:organization_id],
        description: "Total number of duplicate events blocked"
      ),

      # Application Metrics - Deliveries
      counter("zapier_triggers.deliveries.success.count",
        tags: [:organization_id],
        description: "Total number of successful deliveries"
      ),
      counter("zapier_triggers.deliveries.failed.count",
        tags: [:organization_id],
        description: "Total number of failed deliveries"
      ),
      counter("zapier_triggers.deliveries.dead_letter.count",
        tags: [:organization_id],
        description: "Total number of deliveries moved to dead letter queue"
      ),
      summary("zapier_triggers.deliveries.duration",
        tags: [:organization_id],
        unit: {:native, :millisecond},
        description: "Webhook delivery duration"
      ),

      # Application Metrics - Rate Limiting
      counter("zapier_triggers.rate_limit.exceeded.count",
        tags: [:organization_id, :tier],
        description: "Total number of rate limit exceeded events"
      ),

      # Oban Job Metrics
      counter("oban.job.start.count",
        tags: [:worker],
        description: "Total number of Oban jobs started"
      ),
      counter("oban.job.stop.count",
        tags: [:worker],
        description: "Total number of Oban jobs completed"
      ),
      counter("oban.job.exception.count",
        tags: [:worker],
        description: "Total number of Oban job exceptions"
      ),
      summary("oban.job.stop.duration",
        tags: [:worker],
        unit: {:native, :millisecond},
        description: "Oban job execution duration"
      )
    ]
  end

  defp periodic_measurements do
    [
      # A module, function and arguments to be invoked periodically.
      # This function must call :telemetry.execute/3 and a metric must be added above.
      # {ZapierTriggersWeb, :count_users, []}
    ]
  end
end
