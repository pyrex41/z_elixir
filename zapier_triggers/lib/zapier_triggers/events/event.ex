defmodule ZapierTriggers.Events.Event do
  @moduledoc """
  Schema for events ingested through the API.
  Events are stored with their type, payload (JSONB), and optional dedup_id.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "events" do
    field :type, :string
    field :dedup_id, :string
    field :payload, :map

    belongs_to :organization, ZapierTriggers.Organizations.Organization
    has_one :delivery, ZapierTriggers.Events.EventDelivery

    timestamps(type: :utc_datetime)
  end

  @doc """
  Changeset for creating an event.
  """
  def changeset(event, attrs) do
    event
    |> cast(attrs, [:type, :dedup_id, :payload, :organization_id])
    |> validate_required([:type, :payload, :organization_id])
    |> validate_length(:type, min: 1, max: 255)
    |> unique_constraint(:dedup_id)
  end
end
