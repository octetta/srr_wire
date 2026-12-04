defmodule SRR.Transport.Serial do
  @moduledoc """
  `SRR.Transport` for UART / USB serial links.

  Supports two backends:
    * `:circuits_uart` — uses the optional `:circuits_uart` dependency when loaded
    * `:socat` — spawns `socat` (default fallback when `:circuits_uart` is not installed)

  Options:
    * `:device` (required) - e.g. `"/dev/ttyACM0"`
    * `:baud` - baud rate (default `115_200`)
    * `:backend` - `:auto` (default), `:circuits_uart`, or `:socat`
  """

  @behaviour SRR.Transport

  defstruct [:backend, :handle, :owner]

  @impl true
  def framing, do: :cobs

  @impl true
  def open(opts, owner) do
    device = Keyword.fetch!(opts, :device)
    baud = Keyword.get(opts, :baud, 115_200)
    backend = Keyword.get(opts, :backend, :auto)

    case select_backend(backend) do
      :circuits_uart -> open_circuits_uart(device, baud, owner)
      :socat -> open_socat(device, baud, owner)
      {:error, _} = err -> err
    end
  end

  @impl true
  def send_bytes(%__MODULE__{backend: :circuits_uart, handle: pid}, data) do
    uart_mod().write(pid, IO.iodata_to_binary(data))
  end

  def send_bytes(%__MODULE__{backend: :socat, handle: port}, data) do
    Port.command(port, data)
    :ok
  end

  @impl true
  def close(%__MODULE__{backend: :circuits_uart, handle: pid}) do
    if Process.alive?(pid), do: uart_mod().close(pid)
    :ok
  end

  def close(%__MODULE__{backend: :socat, handle: port}) do
    if Port.info(port) != nil, do: Port.close(port)
    :ok
  end

  @doc false
  def handle_owner_info({:circuits_uart, _port, data}, %__MODULE__{backend: :circuits_uart})
      when is_binary(data) do
    {:data, data}
  end

  def handle_owner_info({:circuits_uart, _port, {:error, reason}}, %__MODULE__{
        backend: :circuits_uart
      }) do
    {:closed, {:uart_error, reason}}
  end

  def handle_owner_info({port, {:data, chunk}}, %__MODULE__{backend: :socat, handle: port}) do
    {:data, chunk}
  end

  def handle_owner_info({port, {:exit_status, status}}, %__MODULE__{backend: :socat, handle: port}) do
    {:closed, {:port_exited, status}}
  end

  def handle_owner_info(_msg, _state), do: :ignore

  defp select_backend(:auto) do
    if Code.ensure_loaded?(Circuits.UART), do: :circuits_uart, else: :socat
  end

  defp select_backend(:circuits_uart) do
    if Code.ensure_loaded?(Circuits.UART),
      do: :circuits_uart,
      else: {:error, :circuits_uart_not_loaded}
  end

  defp select_backend(:socat), do: :socat

  defp open_circuits_uart(device, baud, owner) do
    uart = uart_mod()

    with {:ok, pid} <- uart.start_link(),
         :ok <- uart.open(pid, device, speed: baud, active: true) do
      {:ok, %__MODULE__{backend: :circuits_uart, handle: pid, owner: owner}}
    end
  end

  defp uart_mod, do: Module.concat([Circuits, UART])

  defp open_socat(device, baud, owner) do
    case System.find_executable("socat") do
      nil ->
        {:error, :socat_not_found}

      socat ->
        args = ["STDIO", "FILE:#{device},b#{baud},raw,echo=0"]

        port =
          Port.open({:spawn_executable, socat}, [:binary, :exit_status, :use_stdio, args: args])

        {:ok, %__MODULE__{backend: :socat, handle: port, owner: owner}}
    end
  end
end
