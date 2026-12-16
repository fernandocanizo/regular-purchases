defmodule RegularPurchases.Purchasing.Item do
  @moduledoc """
  Something bought again and again, on a period measured in whole months.

  `schedule_kind` is the re-anchoring decision from S3, and it is the single
  most consequential field in the schema:

    * `:consumable` — the clock restarts at purchase. Omega3 runs out as it is
      consumed, so buying it late just moves the next one later.
    * `:fixed` — an external schedule keeps running regardless. The gas company
      keeps billing on its own cycle whether or not you paid November's bill.

  `anchor_period` carries two meanings, which is a deliberate overload: for a
  `:fixed` item it defines the schedule track; for a `:consumable` it is the
  first due month before any purchase exists.

  `anchor_period` is also the lever for correcting a `:fixed` item's schedule:
  editing `period_months` re-derives the whole track from the anchor, so
  moving the anchor is how you say "it only changed cycle in June". See
  `RegularPurchases.Purchasing.Schedule` for the consequence.

  Retiring an item sets `active` to false rather than deleting it, so its
  purchase history survives.
  """
  use Ecto.Schema

  import Ecto.Changeset

  alias RegularPurchases.Purchasing.Category
  alias RegularPurchases.Purchasing.Purchase

  @type t :: %__MODULE__{}

  @kinds [:consumable, :fixed]

  # inserted_at/updated_at follow the phone's clock, not UTC. See
  # RegularPurchases.Clock for why every time in this app is local.
  @timestamps_opts [autogenerate: {RegularPurchases.Clock, :local_now, []}]

  schema "items" do
    field(:name, :string)
    field(:period_months, :integer, default: 1)
    field(:schedule_kind, Ecto.Enum, values: @kinds)
    field(:anchor_period, :date)
    field(:active, :boolean, default: true)

    belongs_to(:category, Category)
    has_many(:purchases, Purchase)

    timestamps()
  end

  @doc "The two scheduling kinds, for building a form without hardcoding them."
  @spec kinds() :: [atom()]
  def kinds, do: @kinds

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(item, attrs) do
    item
    |> cast(attrs, [:name, :period_months, :schedule_kind, :anchor_period, :active, :category_id])
    |> validate_required([:name, :schedule_kind, :anchor_period])
    |> validate_number(:period_months, greater_than_or_equal_to: 1)
    |> normalize_to_month(:anchor_period)
  end

  # A period is a calendar month bucket (S2), so it is always stored pinned to
  # the first. Normalising here means the scheduling rule can rely on it
  # without re-checking, and a hand-written date from a form still works.
  defp normalize_to_month(changeset, field) do
    case get_change(changeset, field) do
      %Date{} = date -> put_change(changeset, field, Date.beginning_of_month(date))
      _ -> changeset
    end
  end
end
