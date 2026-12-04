# srr_wire

[![SPDX: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**SRR (Send / Receive / Reply + Pulse)** is a QNX-inspired synchronous RPC and one-way pulse protocol for cross-boundary links between Elixir/OTP and microcontrollers or C services. `srr_wire` implements both the **32-byte full header** and **4-byte compact header** profiles over **COBS + CRC-16-CCITT** (Serial/Port) or raw **UDP** datagrams. Clean-room C99/Elixir implementation (zero QNX code), designed and extended by Joseph Ellis Stewart (`octetta`).

---

## Installation

```elixir
def deps do
  [
    {:srr_wire, "~> 0.1.0"},
    # Optional: native serial support (falls back to `socat` if omitted)
    {:circuits_uart, "~> 1.5"}
  ]
end
```

---

## 60-Second Quickstart (No Hardware Needed)

Try it directly in `iex` with `Mix.install/1` (no Mix project required):

```elixir
Mix.install([{:srr_wire, github: "octetta/srr_wire"}])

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

## Wire Profiles

Both profiles wrap `[header][payload][CRC-16-CCITT LE]` in **COBS** with a trailing `0x00` delimiter. Receivers auto-detect the profile from byte `0` and reply in the profile the request used.

| Profile | Byte 0 (decoded) | Header Size | `service_id` / `operation_id` | `trans_id` | `ERROR` code |
|---|---|---:|---|---|---|
| `:full` | `0x31` (`"SRR1"`) | `32 B` | `0..65535` | `64-bit` | `flags` field |
| `:compact` | `0xA1..0xA7` (`0xA0 \| type`) | `4 B` | `0..255` | Low `8 bits` (128-slot window) | 1-byte payload |

---

## Transports & Hardware Notes

- **Serial (`SRR.Transport.Serial`)**: Uses `Circuits.UART` when installed (`backend: :auto`), or `socat` (`backend: :socat`). Pass `dtr_wait: true` on Arduino Uno/Nano so `SRR.Client` retries `PING` across the ~1.5–2 s DTR bootloader reset.
- **UDP (`SRR.Transport.UDP`)**: Sends/receives raw `32 B` header + payload datagrams (`srr_udp`).
- **Port (`SRR.Transport.Port`)**: Spawns a local executable (e.g. a POSIX C simulator) over stdin/stdout.
- **AVR firmware**: Lives in [`octetta/srr`](https://github.com/octetta/srr) (`srr_tiny` + `srr_wire`) with a canonical Arduino sketch in [`octetta/srr-beam-avr`](https://github.com/octetta/srr-beam-avr). On ATmega328P (`-DSRR_TINY_SERVER_ONLY -DSRR_TINY_MAX_PAYLOAD=16 -DSRR_TINY_MAX_SERVICES=1 -DSRR_WIRE_COMPACT_ONLY`), `srr_tiny` takes `126 B` endpoint RAM, `173 B` peak stack, and `4,122 B` (12%) Uno sketch flash; pins `0` and `1` (UART RX/TX) are rejected with `{:error, {:remote_error, 0}}`.

---

## Supervised Usage

```elixir
children = [
  {SRR.Client, name: MyApp.AVR, transport: {SRR.FakeDevice, []}, profile: :compact}
]

Supervisor.start_link(children, strategy: :one_for_one)
```

---

## License

MIT — see [LICENSE](LICENSE).
