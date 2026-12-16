defmodule RegularPurchases.Repo.Migrations.CreatePurchasingTables do
  use Ecto.Migration

  def change do
    create table(:categories) do
      add(:name, :string, null: false)
      add(:position, :integer, null: false, default: 0)
    end

    create table(:items) do
      add(:name, :string, null: false)
      add(:category_id, references(:categories, on_delete: :nilify_all))
      add(:period_months, :integer, null: false, default: 1)
      add(:schedule_kind, :string, null: false)
      add(:anchor_period, :date, null: false)
      add(:active, :boolean, null: false, default: true)
      timestamps()
    end

    create(index(:items, [:category_id]))
    create(index(:items, [:active]))

    create table(:purchases) do
      # amount_cents is an INTEGER on purpose. A DECIMAL column would take
      # SQLite's NUMERIC affinity and rewrite exact decimal text into a
      # binary64 REAL, losing both the value and its scale — see risk R1 in the
      # design spec and test/regular_purchases/sqlite_affinity_test.exs.
      add(:item_id, references(:items, on_delete: :delete_all), null: false)
      add(:period, :date, null: false)
      add(:purchased_on, :date, null: false)
      add(:amount_cents, :integer)
      add(:note, :string)
      timestamps()
    end

    # Deliberately NOT unique on (item_id, period): paying a bill twice, or
    # buying a second bottle in the same month, are real events worth recording.
    create(index(:purchases, [:item_id, :period]))
    create(index(:purchases, [:period]))

    # Drives the missing-prices view and the home screen's count badge (S4).
    create(
      index(:purchases, [:item_id],
        where: "amount_cents IS NULL",
        name: :purchases_missing_amount_index
      )
    )
  end
end
