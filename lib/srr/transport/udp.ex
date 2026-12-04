defmodule SRR.Transport.UDP do
  @moduledoc """
  `SRR.Transport` for raw SRR Wire v1 UDP datagrams (`srr_udp`).

  Options:
    * `:host` - destination IP tuple or charlist (default `{127, 0, 0, 1}`)
    * `:port` (required) - destination UDP port
  """

  @behaviour SRR.Transport

  defstruct [:socket, :host, :port, :owner]

  @impl true
  def framing, do: :datagram

  @impl true
  def open(opts, owner) do
    host = Keyword.get(opts, :host, {127, 0, 0, 1})
    port = Keyword.fetch!(opts, :port)

    case :gen_udp.open(0, [:binary, active: true]) do
      {:ok, socket} ->
        {:ok, %__MODULE__{socket: socket, host: host, port: port, owner: owner}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @impl true
  def send_bytes(%__MODULE__{socket: sock, host: host, port: port}, data) do
    :gen_udp.send(sock, host, port, data)
  end

  @impl true
  def close(%__MODULE__{socket: sock}) do
    :gen_udp.close(sock)
    :ok
  end

  @doc false
  def handle_owner_info({:udp, sock, _ip, _port, bin}, %__MODULE__{socket: sock}) do
    {:data, bin}
  end

  def handle_owner_info(_msg, _state), do: :ignore
end
