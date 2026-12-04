defmodule SRR.FakeDevice do
  @moduledoc """
  In-process simulated AVR I/O device implementing `SRR.Transport` over real COBS + CRC-16 frames.

  Enables running every `README`, doctest, and `ExUnit` test without physical hardware or
  compiled C binaries. Rejects UART serial pins `0` and `1` and replies in whichever wire
  profile (`:full` or `:compact`) each incoming request used.
  """

  use GenServer
  @behaviour SRR.Transport

  alias SRR.Wire

  @default_adc %{0 => 512, 1 => 256, 2 => 768, 3 => 1023}

  defstruct [:owner, rx_buf: <<>>, modes: %{}, pins: %{}, pwm: %{}, adc: @default_adc]

  @impl SRR.Transport
  def framing, do: :cobs

  @impl SRR.Transport
  def open(opts, owner) do
    adc = Keyword.get(opts, :adc, @default_adc)
    GenServer.start_link(__MODULE__, {owner, adc})
  end

  @impl SRR.Transport
  def send_bytes(pid, data) do
    GenServer.cast(pid, {:rx_bytes, IO.iodata_to_binary(data)})
    :ok
  end

  @impl SRR.Transport
  def close(pid) do
    if Process.alive?(pid), do: GenServer.stop(pid)
    :ok
  end

  @impl GenServer
  def init({owner, adc}) do
    {:ok, %__MODULE__{owner: owner, adc: adc}}
  end

  @impl GenServer
  def handle_cast({:rx_bytes, chunk}, state) do
    {items, rest} = Wire.split_packets(state.rx_buf <> chunk)

    new_state =
      Enum.reduce(items, %{state | rx_buf: rest}, fn
        {:packet, pkt}, st -> handle_packet(pkt, st)
        {:error, _}, st -> st
      end)

    {:noreply, new_state}
  end

  defp handle_packet(pkt, state) do
    case Wire.decode_frame(pkt) do
      {:ok, %{type: :request, service_id: 1, operation_id: op, payload: pl} = frame} ->
        {reply_type, flags, rep_pl, next_state} = dispatch_io(op, pl, state)

        out =
          Wire.encode_frame(reply_type, 1, op, frame.trans_id, rep_pl,
            profile: frame.profile,
            flags: flags,
            session_id: frame.session_id
          )

        send(next_state.owner, {:srr_transport_data, out})
        next_state

      {:ok, %{type: :request, service_id: svc, operation_id: op} = frame} ->
        out =
          Wire.encode_frame(:error, svc, op, frame.trans_id, <<>>,
            profile: frame.profile,
            flags: 0,
            session_id: frame.session_id
          )

        send(state.owner, {:srr_transport_data, out})
        state

      {:ok, %{type: :pulse, service_id: 1, operation_id: op, payload: pl}} ->
        {_type, _flags, _pl, next_state} = dispatch_io(op, pl, state)
        next_state

      _ ->
        state
    end
  end

  defp dispatch_io(0x01, _pl, state), do: {:reply, 0, "PONG", state}

  defp dispatch_io(0x02, <<pin::8, mode::8>>, state) when pin >= 2 and mode in 0..2 do
    {:reply, 0, <<pin::8, mode::8>>, %{state | modes: Map.put(state.modes, pin, mode)}}
  end

  defp dispatch_io(0x03, <<pin::8, val::8>>, state) when pin >= 2 do
    bit = if val == 0, do: 0, else: 1
    {:reply, 0, <<pin::8, bit::8>>, %{state | pins: Map.put(state.pins, pin, bit)}}
  end

  defp dispatch_io(0x04, <<pin::8>>, state) when pin >= 2 do
    bit = Map.get(state.pins, pin, 0)
    {:reply, 0, <<pin::8, bit::8>>, state}
  end

  defp dispatch_io(0x05, <<ch::8>>, state) do
    raw = Map.get(state.adc, ch, 0)
    {:reply, 0, <<ch::8, raw::16-little>>, state}
  end

  defp dispatch_io(0x06, <<pin::8, duty::8>>, state) when pin >= 2 do
    bit = if duty > 0, do: 1, else: 0

    {:reply, 0, <<pin::8, duty::8>>,
     %{state | pwm: Map.put(state.pwm, pin, duty), pins: Map.put(state.pins, pin, bit)}}
  end

  defp dispatch_io(_op, _pl, state), do: {:error, 0, <<>>, state}
end
