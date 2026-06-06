defmodule TeslaMate.Auth do
  @moduledoc """
  The Auth context.

  Each row in the `tokens` table represents a distinct Tesla account. A row is
  referred to as an "account" throughout the application.
  """

  import Ecto.Query, warn: false

  alias TeslaMate.Repo
  alias TeslaMate.Auth.Tokens

  ### Accounts

  def change_tokens(attrs \\ %{}) do
    %Tokens{} |> Tokens.changeset(attrs)
  end

  def list_accounts do
    Repo.all(from t in Tokens, order_by: t.id)
  end

  def get_account(nil), do: nil
  def get_account(id), do: Repo.get(Tokens, id)

  def get_account!(id), do: Repo.get!(Tokens, id)

  @doc """
  True if every stored account can be decrypted with the current vault key.

  Returns true when there are no accounts yet.
  """
  def can_decrypt_tokens? do
    list_accounts()
    |> Enum.all?(fn %Tokens{access: access, refresh: refresh} ->
      is_binary(access) and is_binary(refresh)
    end)
  end

  @doc """
  Creates a new account from a validated `%TeslaApi.Auth{}` (or compatible map).
  """
  def create_account(%{token: access, refresh_token: refresh}, name \\ nil) do
    %Tokens{}
    |> Tokens.changeset(%{access: access, refresh: refresh, name: name})
    |> Repo.insert()
  end

  @doc """
  Persists refreshed tokens for an existing account.
  """
  # A nil account_id represents a non-persistent session (no account row).
  def save(nil, %{token: _, refresh_token: _}), do: :ok

  def save(account_id, %{token: access, refresh_token: refresh}) do
    case Repo.get(Tokens, account_id) do
      nil ->
        {:error, :account_not_found}

      %Tokens{} = tokens ->
        with {:ok, _tokens} <-
               tokens
               |> Tokens.changeset(%{access: access, refresh: refresh})
               |> Repo.update() do
          :ok
        end
    end
  end

  @doc """
  Updates account attributes (e.g. its display name).
  """
  def update_account(account_id, attrs) do
    Repo.get!(Tokens, account_id)
    |> Tokens.changeset(attrs)
    |> Repo.update()
  end

  def delete_account(account_id) do
    case Repo.get(Tokens, account_id) do
      nil -> {:error, :account_not_found}
      %Tokens{} = tokens -> Repo.delete(tokens)
    end
  end
end
