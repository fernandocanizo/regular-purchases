defmodule RegularPurchases.Purchasing do
  @moduledoc """
  The purchasing context: the queries and commands the screens call.

  This is the only layer that knows about both the database and
  `RegularPurchases.Purchasing.Schedule`. The scheduling rule itself stays
  pure; this module loads rows, hands them over, and writes back what the user
  decided.

  ## Why `as_of` is always passed in

  Nothing here reads the clock. Every function that needs "now" takes the date
  as an argument, because the caller is the only one that knows the user's
  local date: `Date.utc_today/0` is a different day from about 21:00 in
  Argentina, which would move a purchase into the wrong month on exactly the
  evenings when someone is most likely to be shopping. The screen passes the
  device's local date; tests pass a fixed one.
  """

  import Ecto.Query, only: [from: 2]

  alias RegularPurchases.Purchasing.Item
  alias RegularPurchases.Purchasing.Purchase
  alias RegularPurchases.Purchasing.Schedule
  alias RegularPurchases.Repo

  @type line :: Schedule.line()

  @doc """
  Everything still to buy or pay as of `as_of`, oldest period first.

  Each line carries its item with the category preloaded, so the pending
  screen can render and filter without a second query.

  Options:

    * `:category_id` — only items in that category (S6).
  """
  @spec outstanding(Date.t(), keyword()) :: [line()]
  def outstanding(as_of, opts \\ []) do
    items = Repo.all(active_items_query(opts))

    Schedule.outstanding(items, purchases_of(items), as_of)
  end

  @doc """
  Record that the thing on `line` was bought on `purchased_on`.

  Which period the purchase settles depends on the item's kind, and this is
  the whole point of S3:

    * `:fixed` — the period named on the line. November's gas bill stays in
      November's bucket even when it is paid in December, so the month-to-month
      figures stay honest.
    * `:consumable` — the month of `purchased_on`. The clock re-anchors from
      the day it was actually bought, so the spend lands where it happened.

  Options: `:amount_cents` (whole cents, omitted means the price is filled in
  later, per S4) and `:note`.
  """
  @spec settle(line(), Date.t(), keyword()) :: {:ok, Purchase.t()} | {:error, Ecto.Changeset.t()}
  def settle(%{item: item, period: period}, purchased_on, opts \\ []) do
    settled_period =
      case item.schedule_kind do
        :fixed -> period
        :consumable -> Date.beginning_of_month(purchased_on)
      end

    %Purchase{}
    |> Purchase.changeset(%{
      item_id: item.id,
      period: settled_period,
      purchased_on: purchased_on,
      amount_cents: Keyword.get(opts, :amount_cents),
      note: Keyword.get(opts, :note)
    })
    |> Repo.insert()
  end

  @doc """
  Purchases that were ticked but never priced, newest period first.

  This is the working surface for S4: the app has to make a missing price
  *visible*, not merely editable. The item is preloaded so the view can name
  what was bought.
  """
  @spec missing_prices() :: [Purchase.t()]
  def missing_prices do
    Repo.all(
      from(p in Purchase,
        where: is_nil(p.amount_cents),
        order_by: [desc: p.period, desc: p.id],
        preload: [:item]
      )
    )
  end

  @doc "How many purchases are still missing a price, for the home screen badge."
  @spec count_missing_prices() :: non_neg_integer()
  def count_missing_prices do
    Repo.aggregate(from(p in Purchase, where: is_nil(p.amount_cents)), :count)
  end

  @doc """
  Set, correct or clear a purchase's price.

  `nil` puts it back among the missing prices, which is the honest way to undo
  a mistyped amount: zero would claim it was free.
  """
  @spec set_amount(Purchase.t(), non_neg_integer() | nil) ::
          {:ok, Purchase.t()} | {:error, Ecto.Changeset.t()}
  def set_amount(%Purchase{} = purchase, amount_cents) do
    purchase
    |> Purchase.changeset(%{amount_cents: amount_cents})
    |> Repo.update()
  end

  defp active_items_query(opts) do
    query = from(i in Item, where: i.active == true, preload: [:category])

    case Keyword.get(opts, :category_id) do
      nil -> query
      category_id -> from(i in query, where: i.category_id == ^category_id)
    end
  end

  defp purchases_of([]), do: []

  defp purchases_of(items) do
    ids = Enum.map(items, & &1.id)

    Repo.all(
      from(p in Purchase,
        where: p.item_id in ^ids,
        select: %{item_id: p.item_id, period: p.period}
      )
    )
  end
end
