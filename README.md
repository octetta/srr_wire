# srr_wire

[![SPDX: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**SRR (Send / Receive / Reply + Pulse)** is a QNX-inspired synchronous RPC and one-way pulse protocol for cross-boundary links between Elixir/OTP and microcontrollers or C services. `srr_wire` implements both the **32-byte full header** and **4-byte compact header** profiles over **COBS + CRC-16-CCITT** (Serial/Port) or raw **UDP** datagrams. Clean-room C99/Elixir implementation (zero QNX code), designed and extended by Joseph Ellis Stewart (`octetta`).

---

## Installation

Add `srr_wire` to your `mix.exs`:

```elixir
def deps do
  [
    {:srr_wire, "~> 0.1.0"},
    # Optional: enable native serial support instead of socat fallback
    {:circuits_uart, "~> 1.5"}
  ]
end
```

---

## 60-Second Quickstart (No Hardware Needed)

Use `SRR.FakeDevice` to run the AVR I/O service in-process over real COBS + CRC-16 frames:

```elixir
{:ok, client} = SRR.Client.start_link(transport: {SRR.FakeDevice, []}, profile: :compact)

{:ok, "PONG"} = SRR.AVR.ping(client)
:ok = SRR.AVR.pin_mode(client, 13, :output)
:ok = SRR.AVR.gpio_write(client, 13, 1)
{:ok, 1} = SRR.AVR.gpio_read(client, 13)
:ok = SRR.AVR.gpio_pulse(client, 13, 0)
{:ok, 512} = SRR.AVR.adc_read(client, 0)
:ok = SRR.AVR.pwm_write(client, 9, 128)

SRR.Client.stop(client)
```

---

## Real Hardware & Transports

### Serial (Arduino Uno / Nano / P1)

```elixir
{:ok, client} =
  SRR.Client.start_link(
    transport: {SRR.Transport.Serial, device: "/dev/ttyACM0", baud: 115_200},
    profile: :compact,
    dtr_wait: true
  )
```

### UDP (`srr_udp`)

```elixir
{:ok, client} =
  SRR.Client.start_link(transport: {SRR.Transport.UDP, host: {127, 0, 0, 1}, port: 5555})
```

### Supervised Worker

```elixir
children = [
  {SRR.Client, name: MyApp.AVR, transport: {SRR.FakeDevice, []}, profile: :compact}
]

Supervisor.start_link(children, strategy: :one_for_one)
```

---

## Guides

- [Wire Protocol (Full & Compact)](guides/wire_protocol.md)
- [Arduino / AVR Firmware Setup](guides/avr_setup.md)
- [Transports (`Serial`, `UDP`, `Port`, `FakeDevice`)](guides/transports.md)
- [Troubleshooting (Uno DTR Reset & Pins 0/1)](guides/troubleshooting.md)

---

## License

MIT — see [LICENSE](LICENSE).
