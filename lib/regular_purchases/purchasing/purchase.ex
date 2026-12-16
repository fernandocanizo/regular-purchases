defmodule RegularPurchases.Purchasing.Purchase do
  @moduledoc """
  The record that an item was bought, settling one period.

  `period` and `purchased_on` are different things and must never be
  conflated: the period is the obligation being settled, `purchased_on` is the
  day it actually happened. Paying November's gas bill in December records
  `period: ~D[2026-11-01]` and `purchased_on: ~D[2026-12-16]`, which is what
  keeps a month-to-month chart honest (S5).

  `amount_cents` is nullable because ticking the item *is* the record (S4): in
  the supermarket you tick, and fill the price in later. `nil` means "not
  entered yet" and `0` means "it was free"; the missing-prices view depends on
  telling those apart.

  It is an integer, never Ecto's `:decimal` — see risk R1 in the design spec.

  ## Foreign keys on SQLite

  The `item_id` foreign key is enforced by the database, but a violation
  **raises `Ecto.ConstraintError`** instead of returning a changeset error.
  SQLite's "FOREIGN KEY constraint failed" carries no constraint name, so
  `ecto_sqlite3` reports the name as `nil` and `assoc_constraint/2` can never
  match it. Callers that need a friendly error must check the item exists
  first; a raise here means a bug in the caller, not bad user input.
  """
  use Ecto.Schema

  import Ecto.Changeset

  alias RegularPurchases.Purchasing.Item

  @type t :: %__MODULE__{}

  # inserted_at/updated_at follow the phone's clock, not UTC. See
  # RegularPurchases.Clock for why every time in this app is local.
  @timestamps_opts [autogenerate: {RegularPurchases.Clock, :local_now, []}]

  schema "purchases" do
    field(:period, :date)
    field(:purchased_on, :date)
    field(:amount_cents, :integer)
    field(:note, :string)

    belongs_to(:item, Item)

    timestamps()
  end

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(purchase, attrs) do
    purchase
    |> cast(attrs, [:item_id, :period, :purchased_on, :amount_cents, :note])
    |> validate_required([:item_id, :period, :purchased_on])
    |> validate_number(:amount_cents, greater_than_or_equal_to: 0)
    |> normalize_to_month(:period)
  end

  # The period is a month bucket (S2); purchased_on is a real day and is left
  # exactly as given.
  defp normalize_to_month(changeset, field) do
    case get_change(changeset, field) do
      %Date{} = date -> put_change(changeset, field, Date.beginning_of_month(date))
      _ -> changeset
    end
  end
end
