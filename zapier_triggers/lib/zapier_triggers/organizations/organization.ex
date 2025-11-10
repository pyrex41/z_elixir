defmodule ZapierTriggers.Organizations.Organization do
  @moduledoc """
  Schema for organizations that use the Zapier Triggers API.
  Each organization has API keys, webhook configuration, and rate limits.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "organizations" do
    field :name, :string
    field :api_key_hash, :string
    field :webhook_url, :string
    field :rate_limit_per_minute, :integer, default: 100
    field :tier, :string, default: "free"

    # Virtual field for the unhashed API key (only used during creation)
    field :api_key, :string, virtual: true

    timestamps(type: :utc_datetime)
  end

  @doc """
  Changeset for creating or updating an organization.
  """
  def changeset(organization, attrs) do
    organization
    |> cast(attrs, [:name, :api_key, :webhook_url, :rate_limit_per_minute, :tier])
    |> validate_required([:name])
    |> validate_number(:rate_limit_per_minute, greater_than: 0)
    |> validate_inclusion(:tier, ["free", "pro", "business", "enterprise"])
    |> validate_webhook_url()
    |> hash_api_key()
  end

  defp validate_webhook_url(changeset) do
    case get_change(changeset, :webhook_url) do
      nil ->
        changeset

      url ->
        case URI.parse(url) do
          %URI{scheme: scheme, host: host} when scheme in ["http", "https"] and not is_nil(host) ->
            changeset

          _ ->
            add_error(changeset, :webhook_url, "must be a valid HTTP or HTTPS URL")
        end
    end
  end

  defp hash_api_key(changeset) do
    case get_change(changeset, :api_key) do
      nil ->
        changeset

      api_key ->
        changeset
        |> put_change(:api_key_hash, hash_api_key_fast(api_key))
        |> delete_change(:api_key)
    end
  end

  @doc """
  Hashes an API key using SHA256.
  Fast hashing is appropriate for API keys since they are system-generated
  random strings, not user-chosen passwords.
  """
  def hash_api_key_fast(api_key) when is_binary(api_key) do
    :crypto.hash(:sha256, api_key)
    |> Base.encode16(case: :lower)
  end

  @doc """
  Verifies an API key against the stored hash using constant-time comparison.
  """
  def verify_api_key(%__MODULE__{} = organization, api_key) do
    computed_hash = hash_api_key_fast(api_key)
    Plug.Crypto.secure_compare(computed_hash, organization.api_key_hash)
  end
end
