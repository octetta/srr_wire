# Wire Protocol (Full & Compact)

`SRR.Wire` implements **SRR Wire v1**, matching the C99 reference in [`octetta/srr`](https://github.com/octetta/srr/blob/main/docs/SRR_WIRE_PROTOCOL.md).

## Profiles

| Profile | Byte 0 (decoded) | Header Size | `service_id` / `operation_id` | `trans_id` | `ERROR` code |
|---|---|---:|---|---|---|
| `:full` | `0x31` (`"SRR1"`) | `32 B` | `0..65535` (`uint16`) | `64-bit` | `flags` field |
| `:compact` | `0xA1..0xA7` (`0xA0 \| type`) | `4 B` | `0..255` (`uint8`) | Low `8 bits` (128-slot window) | 1-byte payload |

Both profiles wrap `[header][payload][CRC-16-CCITT LE]` in **COBS** with a trailing `0x00` delimiter on stream transports. Receivers auto-detect the profile from byte `0` and reply in the profile the request used.
