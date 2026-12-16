defmodule RegularPurchasesUi.PlaceFilter do
  @moduledoc """
  The row of place chips, and the one definition of what a place filter means.

  Pending and Items both show this. They show it from here rather than each
  building its own, because "the same filters" is a promise that two copies
  would quietly break the first time one of them gained a chip: the set, the
  order, the labels and the meaning of each value all live in this module, and
  a screen chooses only where to put the row.

  ## The three kinds of value

  A selection is one of:

    * `nil` — everything. No `:category_id` reaches the query at all.
    * `:none` — only things with no place, which is what "#{"Sin clasificar"}"
      means. `Purchasing` turns this into `is_nil(category_id)`; it cannot be
      spelled as an id, and `nil` was already taken by "everything".
    * an id — only that place.

  `nil` and `:none` are deliberately different values for deliberately
  different questions. Collapsing them would make "show me everything" and
  "show me the ones I never classified" the same request.
  """

  import Mob.Sigil

  @unclassified_label "Sin clasificar"

  @doc """
  The label on the chip for things with no place.

  Named here so a test asserts the same string the screen renders.
  """
  @spec unclassified_label() :: String.t()
  def unclassified_label, do: @unclassified_label

  @doc """
  Keep a selection only while it still means something.

  A place deleted on the Places screen must not leave another screen filtered
  by it: that reads as an empty list with no chip lit, which is a lie about
  the data. `nil` and `:none` always survive, because neither names a row.
  """
  @spec keep(term(), [map()]) :: term()
  def keep(nil, _categories), do: nil
  def keep(:none, _categories), do: :none
  def keep(id, categories), do: if(Enum.any?(categories, &(&1.id == id)), do: id)

  @doc """
  What `Purchasing.list_items/1` and `outstanding/2` should be asked for.

  Both take the same `:category_id`, so both screens filter through one query.
  """
  @spec query_opts(term()) :: keyword()
  def query_opts(nil), do: []
  def query_opts(selection), do: [category_id: selection]

  @doc """
  The chip row. `tag/1` is given a selection and returns that chip's `on_tap`.

  With no places there is nothing to choose between, so the row is left out
  entirely rather than offered as a lone "All" that filters nothing. The
  unclassified chip only appears alongside at least one place, for the same
  reason.
  """
  @spec chips([map()], term(), (term() -> tuple())) :: map()
  def chips([], _selected, _tag), do: %{type: :column, props: %{}, children: []}

  def chips(categories, selected, tag) do
    named = Enum.map(categories, &chip(&1.name, &1.id, selected, tag))

    %{
      type: :wrap,
      props: %{fill_width: true, spacing: :space_sm, run_spacing: :space_sm},
      children:
        [chip("All", nil, selected, tag)] ++
          named ++ [chip(@unclassified_label, :none, selected, tag)]
    }
  end

  # Tagged by id rather than by name: two places may share a name, and a tag is
  # matched by equality.
  defp chip(label, value, selected, tag) do
    {bg, fg} = if value == selected, do: {:primary, :on_primary}, else: {:surface, :on_surface}
    on_tap = tag.(value)

    ~MOB"""
    <Button
      text={label}
      background={bg}
      text_color={fg}
      text_size={:sm}
      padding={:space_sm}
      corner_radius={:radius_pill}
      fill_width={false}
      on_tap={on_tap}
    />
    """
  end
end
