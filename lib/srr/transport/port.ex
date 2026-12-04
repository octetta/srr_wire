defmodule SRR.Transport.Port do
  @moduledoc """
  `SRR.Transport` wrapping an external OS executable (such as `avr_sim`) over stdin/stdout.

  Options:
    * `:executable` (required) - path to the executable binary
    * `:args` - optional list of CLI arguments (default `[]`)
  """

  @behaviour SRR.Transport

  defstruct [:port, :owner]

  @impl true
  def framing, do: :cobs

  @impl true
  def open(opts, owner) do
    exe = Keyword.fetch!(opts, :executable)
    args = Keyword.get(opts, :args, [])

    if File.exists?(exe) do
      port = Port.open({:spawn_executable, exe}, [:binary, :exit_status, :use_stdio, args: args])
      {:ok, %__MODULE__{port: port, owner: owner}}
    else
      {:error, {:executable_not_found, exe}}
    end
  end

  @impl true
  def send_bytes(%__MODULE__{port: port}, data) do
    Port.command(port, data)
    :ok
  end

  @impl true
  def close(%__MODULE__{port: port}) do
    if Port.info(port) != nil do
      Port.close(port)
    end

    :ok
  end

  @doc false
  def handle_owner_info({port, {:data, chunk}}, %__MODULE__{port: port}) do
    {:data, chunk}
  end

  def handle_owner_info({port, {:exit_status, status}}, %__MODULE__{port: port}) do
    {:closed, {:port_exited, status}}
  end

  def handle_owner_info(_msg, _state), do: :ignore
end
