defmodule SRR.ClientTest do
  use ExUnit.Case, async: true

  alias SRR.{AVR, Client, FakeDevice, Transport.UDP, Wire}

  test "FakeDevice full and compact round-trip, live profile switch, pulse, and pins 0/1 guard" do
    for profile <- [:full, :compact] do
      {:ok, client} = Client.start_link(transport: {FakeDevice, []}, profile: profile)

      assert {:ok, "PONG"} = AVR.ping(client)
      assert :ok = AVR.pin_mode(client, 13, :output)
      assert :ok = AVR.gpio_write(client, 13, 1)
      assert {:ok, 1} = AVR.gpio_read(client, 13)
      assert :ok = AVR.gpio_pulse(client, 13, 0)
      assert {:ok, 0} = AVR.gpio_read(client, 13)
      assert {:ok, 512} = AVR.adc_read(client, 0)
      assert :ok = AVR.pwm_write(client, 9, 128)
      assert {:ok, 1} = AVR.gpio_read(client, 9)

      # UART pins 0 and 1 must be rejected
      assert {:error, {:remote_error, 0}} = AVR.pin_mode(client, 0, :output)
      assert {:error, {:remote_error, 0}} = AVR.gpio_write(client, 1, 1)

      assert :ok = Client.stop(client)
    end

    # Live profile switch without restarting client
    {:ok, client} = Client.start_link(transport: {FakeDevice, []}, profile: :full)
    assert :ok = AVR.gpio_write(client, 13, 1)
    assert Client.info(client).profile == :full

    assert :ok = Client.set_profile(client, :compact)
    assert :ok = AVR.gpio_write(client, 13, 0)
    assert Client.info(client).profile == :compact
    assert :ok = Client.stop(client)
  end

  test "timeout and 8-bit compact window wrap" do
    defmodule SilentTransport do
      @behaviour SRR.Transport
      @impl true
      def framing, do: :cobs
      @impl true
      def open(_opts, _owner), do: {:ok, :ok}
      @impl true
      def send_bytes(:ok, _data), do: :ok
      @impl true
      def close(:ok), do: :ok
    end

    {:ok, client} = Client.start_link(transport: {SilentTransport, []})
    assert {:error, :timeout} = Client.request(client, 1, 1, <<>>, 40)
    assert :ok = Client.stop(client)

    {:ok, fast} = Client.start_link(transport: {FakeDevice, []}, profile: :compact)

    for _ <- 1..260 do
      assert {:ok, "PONG"} = AVR.ping(fast)
    end

    assert :ok = Client.stop(fast)
  end

  test "UDP transport round-trip" do
    {:ok, srv} = :gen_udp.open(0, [:binary, active: false])
    {:ok, port} = :inet.port(srv)

    {:ok, client} = Client.start_link(transport: {UDP, port: port})

    task = Task.async(fn -> AVR.ping(client) end)

    {:ok, {ip, cli_port, bin}} = :gen_udp.recv(srv, 0, 1_000)
    {:ok, req} = Wire.decode_udp_datagram(bin)
    rep = Wire.encode_udp_datagram(:reply, req.service_id, req.operation_id, req.trans_id, "PONG")
    :ok = :gen_udp.send(srv, ip, cli_port, rep)

    assert {:ok, "PONG"} = Task.await(task, 1_000)
    :gen_udp.close(srv)
    assert :ok = Client.stop(client)
  end

  test "child_spec uses explicit :name and Supervisor starts Client cleanly" do
    {:ok, sup} =
      Supervisor.start_link(
        [{Client, name: :named_srr_client, transport: {FakeDevice, []}}],
        strategy: :one_for_one
      )

    assert {:ok, "PONG"} = AVR.ping(:named_srr_client)
    Supervisor.stop(sup)
  end

  test "wire_tap: true records last_wire TX/RX metadata" do
    {:ok, client} =
      Client.start_link(transport: {FakeDevice, []}, profile: :compact, wire_tap: true)

    assert :ok = AVR.pin_mode(client, 13, :output)
    assert :ok = AVR.gpio_write(client, 13, 1)

    wire = Client.last_wire(client)
    assert wire.tx.profile == :compact
    assert wire.tx.type == :request
    assert wire.tx.svc == 1
    assert wire.tx.op == 3
    assert wire.tx.bytes == 10
    assert is_binary(wire.tx.wire_hex)
    assert wire.rx.type == :reply
    assert wire.rx.bytes == 10

    assert :ok = Client.stop(client)
  end
end
