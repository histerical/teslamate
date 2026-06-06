defmodule TeslaMate.Repo.Migrations.MultiAccount do
  use Ecto.Migration

  def up do
    # Each row in private.tokens now represents a distinct Tesla account.
    # Give every account a human-readable label.
    alter table(:tokens, prefix: :private) do
      add(:name, :string)
    end

    # Backfill a default label for any pre-existing account.
    execute("""
    UPDATE private.tokens SET name = 'Account 1' WHERE name IS NULL;
    """)

    # Associate every car with the account it was fetched from.
    alter table(:cars) do
      add(:account_id, references(:tokens, prefix: :private, on_delete: :nilify_all))
    end

    create(index(:cars, [:account_id]))

    # Point all existing cars at the single existing account (if any).
    execute("""
    UPDATE public.cars
    SET account_id = (SELECT id FROM private.tokens ORDER BY id LIMIT 1)
    WHERE account_id IS NULL;
    """)
  end

  def down do
    drop(index(:cars, [:account_id]))

    alter table(:cars) do
      remove(:account_id)
    end

    alter table(:tokens, prefix: :private) do
      remove(:name)
    end
  end
end
