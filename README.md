# srr_wire

[![SPDX: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**SRR (Send / Receive / Reply + Pulse)** is a QNX-inspired synchronous RPC and one-way pulse protocol for cross-boundary links between Elixir/OTP and microcontrollers or C services. `srr_wire` implements both the **32-byte full header** and **4-byte compact header** profiles over **COBS + CRC-16-CCITT** (Serial/Port) or raw **UDP** datagrams. Clean-room C99/Elixir implementation (zero QNX code), designed and extended by Joseph Ellis Stewart (`octetta`).

> **See it in action:** [`octetta/srr-beam-avr`](https://github.com/octetta/srr-beam-avr) (Arduino Uno + [Talk Slides](https://github.com/octetta/srr-beam-avr/tree/main/slides)) &middot; [`octetta/srr-beam-p1`](https://github.com/octetta/srr-beam-p1) (Propeller P1 `SIDcog` / `miniaudio` synth).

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

## Custom Services on Arduino / AVR

`SRR.AVR` (`service_id = 1`) is just one built-in service. To define your own `svc` / `op` handlers on the microcontroller, register a `srr_tiny_handler_t` callback in your sketch (using `srr_tiny` + `srr_wire` from [`octetta/srr`](https://github.com/octetta/srr)):

```c
#include "srr_tiny.h"

static int my_handler(uint16_t svc, uint16_t op,
                      const uint8_t *req, uint8_t req_len,
                      uint8_t *reply, uint8_t reply_cap,
                      uint8_t *out_len, void *user_data) {
    (void)svc; (void)user_data;
    if (op == 0x01 && req_len >= 1 && reply && reply_cap >= 1) {
        reply[0] = (uint8_t)(req[0] + 1); /* echo byte + 1 */
        *out_len = 1;
        return 0; /* sends REPLY in the request's profile (full or compact) */
    }
    return -1; /* sends ERROR */
}

/* In setup(): */
srr_tiny_register_service(&ep, 2 /* service_id */, my_handler, NULL);
```

Then call it directly from Elixir (keep `svc` and `op` in `0..255` for `:compact` mode):

```elixir
{:ok, <<43>>} = SRR.Client.request(client, 2, 0x01, <<42>>)
:ok = SRR.Client.pulse(client, 2, 0x01, <<42>>)
```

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
