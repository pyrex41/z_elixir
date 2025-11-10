defmodule ZapierTriggers.Events.EventDelivery do
  @moduledoc """
  Schema for tracking event delivery status to webhooks.
  Tracks delivery attempts, status, and any errors encountered.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @valid_statuses ["pending", "delivered", "failed", "dead_letter"]

  schema "event_deliveries" do
    field :status, :string, default: "pending"
    field :attempts, :integer, default: 0
    field :response_status, :integer
    field :last_error, :string

    belongs_to :event, ZapierTriggers.Events.Event

    timestamps(type: :utc_datetime)
  end

  @doc """
  Changeset for creating an event delivery.
  """
  def changeset(event_delivery, attrs) do
    event_delivery
    |> cast(attrs, [:status, :attempts, :response_status, :last_error, :event_id])
    |> validate_required([:status, :event_id])
    |> validate_inclusion(:status, @valid_statuses)
    |> validate_number(:attempts, greater_than_or_equal_to: 0)
  end

  @doc """
  Updates the delivery status and attempt count.
  """
  def update_status_changeset(event_delivery, status, response_status \\ nil, error \\ nil) do
    event_delivery
    |> change(%{
      status: status,
      attempts: event_delivery.attempts + 1,
      response_status: response_status,
      last_error: error
    })
    |> validate_inclusion(:status, @valid_statuses)
  end
end
