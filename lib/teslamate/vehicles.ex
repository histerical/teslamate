defmodule TeslaMate.Vehicles do
  use Supervisor

  require Logger

  alias __MODULE__.Vehicle
  alias TeslaMate.Settings.CarSettings
  alias TeslaMate.Log.Car
  alias TeslaMate.{Api, Auth, Log}
  alias TeslaMate.Auth.Tokens

  @name __MODULE__

  def start_link(opts) do
    Supervisor.start_link(__MODULE__, opts, name: @name)
  end

  def list do
    Supervisor.which_children(@name)
    |> Task.async_stream(fn {_, pid, _, _} -> Vehicle.summary(pid) end,
      ordered: false,
      max_concurrency: 10,
      timeout: 5000
    )
    |> Enum.map(fn {:ok, vehicle} -> vehicle end)
    |> Enum.sort_by(fn %Vehicle.Summary{car: %Car{id: id, display_priority: dp}} ->
      {dp, id}
    end)
  end

  def kill do
    Logger.warning("Restarting #{__MODULE__} supervisor")
    __MODULE__ |> Process.whereis() |> Process.exit(:kill)
  end

  def restart do
    with :ok <- Supervisor.stop(@name, :normal),
         :ok <- block_until_started(250) do
      :ok
    end
  end

  defdelegate summary(id), to: Vehicle
  defdelegate resume_logging(id), to: Vehicle
  defdelegate suspend_logging(id), to: Vehicle
  defdelegate subscribe_to_summary(id), to: Vehicle
  defdelegate subscribe_to_fetch(id), to: Vehicle

  # Callbacks

  @impl true
  def init(opts) do
    vehicle_mod = Keyword.get(opts, :vehicle, Vehicle)

    children =
      opts
      |> account_groups()
      |> Enum.flat_map(fn {account_id, vehicles} ->
        api = api_dep(account_id)

        Enum.map(vehicles, fn vehicle ->
          {vehicle_mod, car: create_or_update!(account_id, vehicle), deps_api: api}
        end)
      end)
      |> Enum.uniq_by(fn {_mod, child_opts} -> Keyword.fetch!(child_opts, :car).id end)
      |> Enum.filter(fn {_mod, child_opts} ->
        Keyword.fetch!(child_opts, :car).settings.enabled
      end)

    Supervisor.init(children,
      strategy: :one_for_one,
      max_restarts: 5,
      max_seconds: 60
    )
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

  # Groups the vehicles to start by the account they belong to.
  #
  # When an explicit `:vehicles` list is supplied (e.g. in tests) it is treated
  # as a single account-less group. Otherwise every configured account is
  # queried, plus a final account-less group covering any orphaned cars (cars
  # without an `account_id`, e.g. pre-migration data).
  defp account_groups(opts) do
    case Keyword.get(opts, :vehicles) do
      nil ->
        accounts =
          Auth.list_accounts()
          |> Enum.map(fn %Tokens{id: id} -> {id, list_vehicles!(id)} end)

        accounts ++ [{nil, fallback_vehicles(nil)}]

      vehicles ->
        [{nil, vehicles}]
    end
  end

  defp api_dep(nil), do: Api
  defp api_dep(account_id), do: {Api, Api.name_for(account_id)}

  defp list_vehicles!(account_id) do
    case Api.list_vehicles(Api.name_for(account_id)) do
      {:error, :not_signed_in} ->
        fallback_vehicles(account_id)

      {:error, reason} ->
        Logger.warning("Could not get vehicles for account #{account_id}: #{inspect(reason)}")
        fallback_vehicles(account_id)

      {:ok, []} ->
        fallback_vehicles(account_id)

      {:ok, vehicles} ->
        vehicles
    end
  end

  defp fallback_vehicles(account_id) do
    vehicles =
      Log.list_cars()
      |> Enum.filter(fn %Car{account_id: aid} -> aid == account_id end)
      |> Enum.map(fn %Car{eid: eid, vid: vid, vin: vin, name: name} ->
        %TeslaApi.Vehicle{id: eid, vin: vin, vehicle_id: vid, display_name: name}
      end)

    if vehicles != [] do
      Logger.warning("Using fallback vehicles:\n\n#{inspect(vehicles, pretty: true)}")
    end

    vehicles
  end

  def create_or_update!(account_id, %TeslaApi.Vehicle{} = vehicle) do
    unless is_nil(name = vehicle.display_name), do: Logger.info("Starting logger for '#{name}'")

    {:ok, %Car{} = car} =
      with nil <- Log.get_car_by(vin: vehicle.vin),
           nil <- Log.get_car_by(vid: vehicle.vehicle_id),
           nil <- Log.get_car_by(eid: vehicle.id) do
        settings =
          case Vehicle.identify(vehicle) do
            {:ok, %{model: m, trim_badging: trim_badging, marketing_name: marketing_name}}
            when m in ["S", "X"] and (trim_badging == nil or is_binary(marketing_name)) ->
              %CarSettings{suspend_min: 12}

            {:ok, %{model: m}} when m in ["3", "Y"] ->
              %CarSettings{suspend_min: 12}

            _ ->
              %CarSettings{}
          end

        %Car{settings: settings}
      end
      |> Car.changeset(%{
        name: vehicle.display_name,
        eid: vehicle.id,
        vid: vehicle.vehicle_id,
        vin: vehicle.vin,
        account_id: account_id
      })
      |> Log.create_or_update_car()

    car
  end
end
