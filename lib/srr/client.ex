defmodule SRR.Client do
  @moduledoc """
  OTP `GenServer` client for SRR Wire v1 endpoints.

  Supports both **Full (32-byte header)** and **Compact (4-byte header)**
  profiles over any `SRR.Transport` (`SRR.Transport.Serial`, `SRR.Transport.UDP`,
  `SRR.Transport.Port`, or `SRR.FakeDevice` for hardware-free testing).

  ## Documented Error Tuples

    * `{:error, :timeout}` — request exceeded `timeout` waiting for a reply
    * `{:error, :window_full}` — compact mode has 128 in-flight requests or an 8-bit `tid` collision
    * `{:error, {:remote_error, code}}` — remote endpoint returned an `SRR_WIRE_ERROR` frame
    * `{:error, {:transport_closed, reason}}` — underlying transport exited or closed
    * `{:error, {:send_failed, reason}}` — transport failed to transmit the encoded frame

  """

  use GenServer
  import Bitwise
  require Logger
  alias SRR.Wire

  @default_timeout 2_000
  @max_compact_window 128

  @type transport_spec ::
          {module(), keyword()}
          | {:fake, keyword()}
          | {:sim, Path.t()}
          | {:serial, String.t(), pos_integer()}
          | {:udp, :inet.ip_address() | charlist(), :inet.port_number()}

  @type client_error ::
          :timeout
          | :window_full
          | {:remote_error, non_neg_integer()}
          | {:transport_closed, term()}
          | {:send_failed, term()}

  defstruct [
    :transport_mod,
    :transport_state,
    :transport_spec,
    :notify,
    profile: :full,
    session_id: 1,
    next_tid: 1,
    rx_buf: <<>>,
    pending: %{},
    wire_tap: false,
    last_tx: nil,
    last_rx: nil
  ]

  @doc """
  Returns a child specification for supervising `SRR.Client`.
  """
  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(opts) do
    %{
      id: Keyword.get(opts, :name, __MODULE__),
      start: {__MODULE__, :start_link, [opts]},
      type: :worker,
      restart: :permanent,
      shutdown: 5_000
    }
  end

  @doc """
  Starts an `SRR.Client` linked to the caller.

  Options:
    * `:transport` (required) — `{SRR.FakeDevice, []}`, `{SRR.Transport.Serial, device: "/dev/ttyACM0"}`,
      `{SRR.Transport.UDP, port: 5555}`, `{SRR.Transport.Port, executable: "..."}`, or shorthands
      `{:fake, []}`, `{:sim, path}`, `{:serial, device, baud}`, `{:udp, host, port}`.
    * `:profile` — `:full` (default) or `:compact`
    * `:session_id` — 32-bit session ID for `:full` frames (default `1`)
    * `:name` — optional GenServer registration name
    * `:notify` — optional PID to receive `{:srr_pulse, frame}` messages
    * `:dtr_wait` — retry `PING` on serial open for Uno DTR reset (default `false`)
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) when is_list(opts) do
    {gen_opts, init_opts} = Keyword.split(opts, [:name])
    GenServer.start_link(__MODULE__, init_opts, gen_opts)
  end

  @doc "Stops the client gracefully and closes its transport."
  @spec stop(GenServer.server()) :: :ok
  def stop(server), do: GenServer.stop(server)

  @doc "Returns runtime metadata for the client (`pid`, `profile`, `session_id`, `transport`)."
  @spec info(GenServer.server()) :: map()
  def info(server), do: GenServer.call(server, :info)

  @doc "Returns the last TX/RX wire metadata when `wire_tap: true` is enabled."
  @spec last_wire(GenServer.server()) :: map()
  def last_wire(server), do: GenServer.call(server, :last_wire)

  @doc "Switches the outbound wire profile (`:full` or `:compact`) live without restarting."
  @spec set_profile(GenServer.server(), Wire.profile()) :: :ok
  def set_profile(server, profile) when profile in [:full, :compact] do
    GenServer.call(server, {:set_profile, profile})
  end

  @doc "Sends a synchronous SRR `REQUEST` and waits up to `timeout` ms for `REPLY` or `ERROR`."
  @spec request(GenServer.server(), non_neg_integer(), non_neg_integer(), binary(), timeout()) ::
          {:ok, binary()} | {:error, client_error()}
  def request(server, service_id, op_id, payload \\ <<>>, timeout \\ @default_timeout)
      when is_integer(service_id) and is_integer(op_id) and is_binary(payload) do
    GenServer.call(server, {:request, service_id, op_id, payload, timeout}, timeout + 500)
  end

  @doc "Sends an asynchronous one-way `PULSE` frame (no reply)."
  @spec pulse(GenServer.server(), non_neg_integer(), non_neg_integer(), binary()) :: :ok
  def pulse(server, service_id, op_id, payload \\ <<>>)
      when is_integer(service_id) and is_integer(op_id) and is_binary(payload) do
    GenServer.cast(server, {:pulse, service_id, op_id, payload})
  end

  # ---------------------------------------------------------------------------
  # GenServer Callbacks
  # ---------------------------------------------------------------------------

  @impl true
  def init(opts) do
    spec = Keyword.fetch!(opts, :transport)
    {mod, t_opts} = normalize_transport(spec)
    profile = Keyword.get(opts, :profile, :full)
    session_id = Keyword.get(opts, :session_id, 1)
    notify = Keyword.get(opts, :notify)
    wire_tap = Keyword.get(opts, :wire_tap, false)

    case mod.open(t_opts, self()) do
      {:ok, t_state} ->
        if Keyword.get(opts, :dtr_wait, false) and mod == SRR.Transport.Serial do
          wait_for_serial_ready(mod, t_state, profile, session_id)
        end

        {:ok,
         %__MODULE__{
           transport_mod: mod,
           transport_state: t_state,
           transport_spec: spec,
           profile: profile,
           session_id: session_id,
           notify: notify,
           wire_tap: wire_tap
         }}

      {:error, reason} ->
        {:stop, reason}
    end
  end

  @impl true
  def handle_call(:info, _from, state) do
    {:reply,
     %{
       pid: inspect(self()),
       transport: inspect(state.transport_spec),
       profile: state.profile,
       session_id: state.session_id
     }, state}
  end

  def handle_call(:last_wire, _from, state) do
    {:reply, %{tx: state.last_tx, rx: state.last_rx}, state}
  end

  def handle_call({:set_profile, profile}, _from, state) do
    {:reply, :ok, %{state | profile: profile}}
  end

  def handle_call({:request, service_id, op_id, payload, timeout}, from, state) do
    tid = state.next_tid
    key = pending_key(state.profile, tid)

    if state.profile == :compact and
         (map_size(state.pending) >= @max_compact_window or Map.has_key?(state.pending, key)) do
      {:reply, {:error, :window_full}, state}
    else
      frame =
        encode_for_transport(
          state.transport_mod.framing(),
          :request,
          service_id,
          op_id,
          tid,
          payload,
          state
        )

      case state.transport_mod.send_bytes(state.transport_state, frame) do
        :ok ->
          timer_ref = Process.send_after(self(), {:req_timeout, key}, timeout)
          pending = Map.put(state.pending, key, {from, timer_ref})

          next_state =
            %{state | next_tid: tid + 1, pending: pending}
            |> maybe_tap_tx(:request, service_id, op_id, key, payload, frame)

          {:noreply, next_state}

        {:error, reason} ->
          {:reply, {:error, {:send_failed, reason}}, state}
      end
    end
  end

  @impl true
  def handle_cast({:pulse, service_id, op_id, payload}, state) do
    frame =
      encode_for_transport(
        state.transport_mod.framing(),
        :pulse,
        service_id,
        op_id,
        0,
        payload,
        state
      )

    _ = state.transport_mod.send_bytes(state.transport_state, frame)
    {:noreply, maybe_tap_tx(state, :pulse, service_id, op_id, 0, payload, frame)}
  end

  @impl true
  def handle_info({:srr_transport_data, chunk}, state) do
    {:noreply, ingest_bytes(chunk, state)}
  end

  def handle_info({:srr_transport_closed, reason}, state) do
    fail_all_pending(state, {:transport_closed, reason})
    {:stop, {:transport_closed, reason}, %{state | pending: %{}}}
  end

  def handle_info({:req_timeout, key}, state) do
    case Map.pop(state.pending, key) do
      {{from, _timer}, pending} ->
        GenServer.reply(from, {:error, :timeout})
        {:noreply, %{state | pending: pending}}

      {nil, _pending} ->
        {:noreply, state}
    end
  end

  def handle_info(msg, state) do
    if function_exported?(state.transport_mod, :handle_owner_info, 2) do
      case state.transport_mod.handle_owner_info(msg, state.transport_state) do
        {:data, chunk} ->
          {:noreply, ingest_bytes(chunk, state)}

        {:closed, reason} ->
          fail_all_pending(state, {:transport_closed, reason})
          {:stop, {:transport_closed, reason}, %{state | pending: %{}}}

        :ignore ->
          {:noreply, state}
      end
    else
      {:noreply, state}
    end
  end

  @impl true
  def terminate(_reason, state) do
    if state.transport_mod && state.transport_state do
      state.transport_mod.close(state.transport_state)
    end

    :ok
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  defp normalize_transport({mod, opts}) when is_atom(mod) and is_list(opts) do
    case mod do
      :fake -> {SRR.FakeDevice, opts}
      :sim -> {SRR.Transport.Port, [executable: Keyword.get(opts, :executable, "")]}
      _ -> {mod, opts}
    end
  end

  defp normalize_transport({:sim, path}) when is_binary(path),
    do: {SRR.Transport.Port, [executable: path]}

  defp normalize_transport({:serial, dev, baud}),
    do: {SRR.Transport.Serial, [device: dev, baud: baud]}

  defp normalize_transport({:udp, host, port}),
    do: {SRR.Transport.UDP, [host: host, port: port]}

  defp encode_for_transport(:cobs, type, svc, op, tid, payload, state) do
    Wire.encode_frame(type, svc, op, tid, payload,
      profile: state.profile,
      session_id: state.session_id
    )
  end

  defp encode_for_transport(:datagram, type, svc, op, tid, payload, state) do
    Wire.encode_udp_datagram(type, svc, op, tid, payload, session_id: state.session_id)
  end

  defp ingest_bytes(chunk, state) do
    case state.transport_mod.framing() do
      :cobs ->
        {items, rest} = Wire.split_packets(state.rx_buf <> chunk)

        Enum.reduce(items, %{state | rx_buf: rest}, fn
          {:packet, pkt}, st ->
            dispatch_decoded(Wire.decode_frame(pkt), byte_size(pkt) + 1, st)

          {:error, reason}, st ->
            Logger.warning("SRR wire framing error: #{inspect(reason)}")
            st
        end)

      :datagram ->
        dispatch_decoded(Wire.decode_udp_datagram(chunk), byte_size(chunk), state)
    end
  end

  defp dispatch_decoded(
         {:ok, %{type: :reply, trans_id: tid, payload: payload} = frame},
         rx_bytes,
         state
       ) do
    key = pending_key(frame.profile, tid)
    st = maybe_tap_rx(state, frame, payload, rx_bytes)

    case Map.pop(st.pending, key) do
      {{from, timer}, pending} ->
        Process.cancel_timer(timer)
        GenServer.reply(from, {:ok, payload})
        %{st | pending: pending}

      {nil, _} ->
        st
    end
  end

  defp dispatch_decoded(
         {:ok, %{type: :error, trans_id: tid, flags: flags} = frame},
         rx_bytes,
         state
       ) do
    key = pending_key(frame.profile, tid)
    st = maybe_tap_rx(state, frame, <<flags::8>>, rx_bytes)

    case Map.pop(st.pending, key) do
      {{from, timer}, pending} ->
        Process.cancel_timer(timer)
        GenServer.reply(from, {:error, {:remote_error, flags}})
        %{st | pending: pending}

      {nil, _} ->
        st
    end
  end

  defp dispatch_decoded({:ok, %{type: :pulse} = frame}, _rx_bytes, state) do
    if is_pid(state.notify), do: send(state.notify, {:srr_pulse, frame})
    state
  end

  defp dispatch_decoded({:ok, _other}, _rx_bytes, state), do: state

  defp dispatch_decoded({:error, reason}, _rx_bytes, state) do
    Logger.warning("SRR wire decode error: #{inspect(reason)}")
    state
  end

  defp maybe_tap_tx(%{wire_tap: false} = state, _type, _svc, _op, _tid, _payload, _frame),
    do: state

  defp maybe_tap_tx(%{wire_tap: true} = state, type, svc, op, tid, payload, frame) do
    tx = %{
      profile: state.profile,
      type: type,
      svc: svc,
      op: op,
      tid: tid,
      payload_hex: Base.encode16(payload, case: :lower),
      bytes: byte_size(frame),
      wire_hex: Base.encode16(frame, case: :lower)
    }

    %{state | last_tx: tx, last_rx: nil}
  end

  defp maybe_tap_rx(%{wire_tap: false} = state, _frame, _payload, _rx_bytes), do: state

  defp maybe_tap_rx(%{wire_tap: true} = state, frame, payload, rx_bytes) do
    rx = %{
      profile: frame.profile,
      type: frame.type,
      svc: frame.service_id,
      op: frame.operation_id,
      tid: frame.trans_id,
      payload_hex: Base.encode16(payload, case: :lower),
      bytes: rx_bytes
    }

    %{state | last_rx: rx}
  end

  defp pending_key(:compact, tid), do: tid &&& 0xFF
  defp pending_key(:full, tid), do: tid

  defp fail_all_pending(state, reason) do
    for {_key, {from, timer}} <- state.pending do
      Process.cancel_timer(timer)
      GenServer.reply(from, {:error, reason})
    end
  end

  defp wait_for_serial_ready(mod, t_state, profile, session_id) do
    do_wait_serial(mod, t_state, profile, session_id, <<>>, 12)
  end

  defp do_wait_serial(_mod, _t_state, _profile, _session_id, _buf, 0), do: :ok

  defp do_wait_serial(mod, t_state, profile, session_id, buf, attempts_left) do
    ping = Wire.encode_frame(:request, 1, 0x01, 0, <<>>, profile: profile, session_id: session_id)
    _ = mod.send_bytes(t_state, ping)

    receive do
      msg ->
        chunk =
          if function_exported?(mod, :handle_owner_info, 2) do
            case mod.handle_owner_info(msg, t_state) do
              {:data, data} -> data
              _ -> <<>>
            end
          else
            <<>>
          end

        {items, rest} = Wire.split_packets(buf <> chunk)

        pong? =
          Enum.any?(items, fn
            {:packet, pkt} ->
              match?({:ok, %{type: :reply, payload: "PONG"}}, Wire.decode_frame(pkt))

            _ ->
              false
          end)

        if pong?,
          do: :ok,
          else: do_wait_serial(mod, t_state, profile, session_id, rest, attempts_left - 1)
    after
      250 ->
        do_wait_serial(mod, t_state, profile, session_id, buf, attempts_left - 1)
    end
  end
end
