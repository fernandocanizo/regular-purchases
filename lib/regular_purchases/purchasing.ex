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

  alias RegularPurchases.Purchasing.Category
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
      `:none` selects only the items with no category at all.
  """
  @spec outstanding(Date.t(), keyword()) :: [line()]
  def outstanding(as_of, opts \\ []) do
    items = Repo.all(items_query(opts))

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
  Purchases newest period first, for the history screen.

  Retired items' purchases are included: retiring an item preserves its history
  (S3), so hiding it here would defeat the point of the `active` flag.

  Options `:limit` and `:offset` page the list. The screen pages rather than
  loading everything because `<LazyList>` builds only the visible rows and Mob
  has no LiveView-style `stream` — the list lives in assigns, so its length is
  the app's memory.

  Two purchases in the same period come back newest id first, so paging is
  stable: `ORDER BY period DESC` alone leaves ties for SQLite to break however
  it likes, which can repeat or skip a row between pages.
  """
  @spec history(keyword()) :: [Purchase.t()]
  def history(opts \\ []) do
    query =
      from(p in Purchase,
        order_by: [desc: p.period, desc: p.id],
        preload: [item: :category]
      )

    query = if limit = Keyword.get(opts, :limit), do: from(p in query, limit: ^limit), else: query

    query =
      if offset = Keyword.get(opts, :offset), do: from(p in query, offset: ^offset), else: query

    Repo.all(query)
  end

  @doc """
  Remove a purchase, which is how a mistaken tick is undone.

  The period it settled becomes outstanding again, and the item is untouched.
  This is deliberately not on the Pending screen: a toggle returning to false
  is a stray finger, while deleting a row from the history is a decision.
  """
  @spec delete_purchase(Purchase.t()) :: {:ok, Purchase.t()} | {:error, Ecto.Changeset.t()}
  def delete_purchase(%Purchase{} = purchase), do: Repo.delete(purchase)

  @doc """
  What one period cost, in cents.

  Purchases with no price contribute nothing rather than making the total
  unknown: a partially priced month is still worth seeing. `Repo.aggregate`
  returns `nil` when every row is `NULL`, which would read as "no data" where
  the honest answer is zero so far.
  """
  @spec period_total(Date.t()) :: non_neg_integer()
  def period_total(%Date{} = period) do
    month = Date.beginning_of_month(period)

    from(p in Purchase, where: p.period == ^month)
    |> Repo.aggregate(:sum, :amount_cents)
    |> Kernel.||(0)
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

  # ── categories ─────────────────────────────────────────────────────────────

  @doc "Categories in chip order: by position, then by name (S6)."
  @spec list_categories() :: [Category.t()]
  def list_categories do
    Repo.all(from(c in Category, order_by: [asc: c.position, asc: c.name]))
  end

  @doc "The category with this id, raising if there is none."
  @spec get_category!(term()) :: Category.t()
  def get_category!(id), do: Repo.get!(Category, id)

  @doc "Add a place where things are bought."
  @spec create_category(map()) :: {:ok, Category.t()} | {:error, Ecto.Changeset.t()}
  def create_category(attrs) do
    %Category{} |> Category.changeset(attrs) |> Repo.insert()
  end

  @doc "Rename or reposition a category."
  @spec update_category(Category.t(), map()) ::
          {:ok, Category.t()} | {:error, Ecto.Changeset.t()}
  def update_category(%Category{} = category, attrs) do
    category |> Category.changeset(attrs) |> Repo.update()
  end

  @doc """
  Remove a category.

  Its items survive, uncategorised: the foreign key is `ON DELETE SET NULL`, so
  dropping a filter chip never takes the things you buy with it.
  """
  @spec delete_category(Category.t()) :: {:ok, Category.t()} | {:error, Ecto.Changeset.t()}
  def delete_category(%Category{} = category), do: Repo.delete(category)

  @doc "A changeset for a category form."
  @spec change_category(Category.t(), map()) :: Ecto.Changeset.t()
  def change_category(%Category{} = category, attrs \\ %{}) do
    Category.changeset(category, attrs)
  end

  # ── items ──────────────────────────────────────────────────────────────────

  @doc """
  Items by name, with their category preloaded.

  Options:

    * `:include_inactive` — include retired items (default `false`)
    * `:category_id` — only items in that category
      `:none` selects only the items with no category at all.
  """
  @spec list_items(keyword()) :: [Item.t()]
  def list_items(opts \\ []), do: Repo.all(items_query(opts))

  @doc "The item with this id, or `nil`."
  @spec get_item(term()) :: Item.t() | nil
  def get_item(id), do: Repo.one(from(i in Item, where: i.id == ^id, preload: [:category]))

  @doc "The item with this id, raising if there is none."
  @spec get_item!(term()) :: Item.t()
  def get_item!(id), do: Repo.one!(from(i in Item, where: i.id == ^id, preload: [:category]))

  @doc """
  Add something bought again and again.

  `:period_months` defaults to 1 and need not be given (S1). `:anchor_period`
  is required: it is the schedule track for a `:fixed` item and the first due
  month for a `:consumable`, and only the caller knows the device's current
  month — see `RegularPurchases.Clock`.
  """
  @spec create_item(map()) :: {:ok, Item.t()} | {:error, Ecto.Changeset.t()}
  def create_item(attrs), do: %Item{} |> Item.changeset(attrs) |> Repo.insert()

  @doc "Edit an item's name, category, period, kind or anchor."
  @spec update_item(Item.t(), map()) :: {:ok, Item.t()} | {:error, Ecto.Changeset.t()}
  def update_item(%Item{} = item, attrs), do: item |> Item.changeset(attrs) |> Repo.update()

  @doc """
  Retire an item: it stops appearing in lists and owing periods, and keeps
  every purchase ever recorded against it (S3).
  """
  @spec retire_item(Item.t()) :: {:ok, Item.t()} | {:error, Ecto.Changeset.t()}
  def retire_item(%Item{} = item), do: update_item(item, %{active: false})

  @doc "Bring a retired item back."
  @spec restore_item(Item.t()) :: {:ok, Item.t()} | {:error, Ecto.Changeset.t()}
  def restore_item(%Item{} = item), do: update_item(item, %{active: true})

  @doc """
  Delete an item outright, for fixing a mistyped entry.

  Refuses with `{:error, :has_purchases}` once anything has been bought against
  it. The foreign key cascades, so deleting such an item would silently destroy
  its purchase history; retiring it is the operation that was wanted.
  """
  @spec delete_item(Item.t()) :: {:ok, Item.t()} | {:error, :has_purchases | Ecto.Changeset.t()}
  def delete_item(%Item{} = item) do
    if Repo.exists?(from(p in Purchase, where: p.item_id == ^item.id)) do
      {:error, :has_purchases}
    else
      Repo.delete(item)
    end
  end

  @doc "A changeset for an item form."
  @spec change_item(Item.t(), map()) :: Ecto.Changeset.t()
  def change_item(%Item{} = item, attrs \\ %{}), do: Item.changeset(item, attrs)

  # ── shared ─────────────────────────────────────────────────────────────────

  defp items_query(opts) do
    query = from(i in Item, order_by: [asc: i.name], preload: [:category])

    query =
      if Keyword.get(opts, :include_inactive, false),
        do: query,
        else: from(i in query, where: i.active == true)

    case Keyword.get(opts, :category_id) do
      nil -> query
      # `nil` already means "no filter", so the question "which things did I
      # never give a place to?" needs a value of its own.
      :none -> from(i in query, where: is_nil(i.category_id))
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
