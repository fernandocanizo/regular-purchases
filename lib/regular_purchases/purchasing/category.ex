defmodule RegularPurchases.Purchasing.Category do
  @moduledoc """
  A place where things are bought — farmacy, dry fruits, general provisions,
  utility bills.

  Categories exist to filter the pending list (S6): standing in the farmacy,
  you want to see only what the farmacy sells. `position` is the order the
  filter chips appear in.
  """
  use Ecto.Schema

  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "categories" do
    field(:name, :string)
    field(:position, :integer, default: 0)
  end

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(category, attrs) do
    category
    |> cast(attrs, [:name, :position])
    |> validate_required([:name])
    |> validate_number(:position, greater_than_or_equal_to: 0)
  end
end
