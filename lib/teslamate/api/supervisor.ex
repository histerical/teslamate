defmodule TeslaMate.Api.Supervisor do
  use Supervisor

  alias TeslaMate.Api
  alias TeslaMate.Auth
  alias TeslaMate.Auth.Tokens

  @name __MODULE__

  def start_link(opts) do
    Supervisor.start_link(__MODULE__, opts, name: @name)
  end

  @doc """
  Tears the supervisor down and starts it back up so that it re-reads the set of
  configured accounts. Used after an account is added or removed.
  """
  def restart do
    with :ok <- Supervisor.stop(@name, :normal),
         :ok <- block_until_started(250) do
      :ok
    end
  end

  @impl true
  def init(opts) do
    children =
      opts
      |> Keyword.get_lazy(:accounts, &Auth.list_accounts/0)
      |> Enum.map(fn %Tokens{id: id} ->
        Supervisor.child_spec({Api, account_id: id}, id: Api.name_for(id))
      end)

    Supervisor.init(children, strategy: :one_for_one, max_restarts: 5, max_seconds: 60)
  end

  # Private

  defp block_until_started(0), do: {:error, :restart_failed}

  defp block_until_started(retries) when retries > 0 do
    with pid when is_pid(pid) <- Process.whereis(@name),
         true <- Process.alive?(pid) do
      :ok
    else
      _ ->
        Process.sleep(10)
        block_until_started(retries - 1)
    end
  end
end
