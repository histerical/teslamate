defmodule TeslaMate.AuthTest do
  use TeslaMate.DataCase

  alias TeslaMate.Auth
  alias TeslaMate.Auth.Tokens

  setup do
    start_supervised!(TeslaMate.Vault)
    :ok
  end

  describe "accounts" do
    @valid_attrs %{refresh_token: "some refresh token", token: "some access token"}
    @update_attrs %{
      refresh_token: "some updated refresh token",
      token: "some updated access token"
    }

    test "create_account/2 creates a new account" do
      assert Auth.list_accounts() == []

      assert {:ok, %Tokens{id: id} = tokens} = Auth.create_account(@valid_attrs, "Personal")
      assert tokens.refresh == "some refresh token"
      assert tokens.access == "some access token"
      assert tokens.name == "Personal"

      assert [%Tokens{id: ^id}] = Auth.list_accounts()
      assert %Tokens{id: ^id} = Auth.get_account(id)
    end

    test "supports multiple accounts" do
      assert {:ok, %Tokens{id: id1}} = Auth.create_account(@valid_attrs, "First")
      assert {:ok, %Tokens{id: id2}} = Auth.create_account(@update_attrs, "Second")

      assert id1 != id2
      assert [%Tokens{id: ^id1}, %Tokens{id: ^id2}] = Auth.list_accounts()
    end

    test "save/2 updates the tokens of an existing account" do
      assert {:ok, %Tokens{id: id}} = Auth.create_account(@valid_attrs)

      assert :ok = Auth.save(id, @update_attrs)

      assert %Tokens{} = tokens = Auth.get_account(id)
      assert tokens.refresh == "some updated refresh token"
      assert tokens.access == "some updated access token"
    end

    test "save/2 with an unknown account returns an error" do
      assert {:error, :account_not_found} = Auth.save(-1, @update_attrs)
    end

    test "create_account/2 with invalid data returns error changeset" do
      assert {:error, %Ecto.Changeset{} = changeset} =
               Auth.create_account(%{refresh_token: nil, token: nil})

      assert %{refresh: ["can't be blank"], access: ["can't be blank"]} ==
               errors_on(changeset)
    end

    test "delete_account/1 removes the account" do
      assert {:ok, %Tokens{id: id}} = Auth.create_account(@valid_attrs)
      assert {:ok, %Tokens{}} = Auth.delete_account(id)
      assert Auth.list_accounts() == []
      assert {:error, :account_not_found} = Auth.delete_account(id)
    end
  end
end
