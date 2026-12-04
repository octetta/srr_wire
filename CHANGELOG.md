# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-04

### Added
- `SRR.Wire`: CRC-16-CCITT (False), COBS encode/decode, streaming packet splitter (`split_packets/2`) with `max_frame_bytes` cap and `0x00` resync, raw UDP datagram codec, and Full (`32 B`) + Compact (`4 B`) frame codecs with auto-detection on decode.
- `SRR.Client`: Supervised `GenServer` (`child_spec/1`, explicit `:name`) with live `set_profile/2` switching, 64-bit `trans_id` correlation, 128-slot 8-bit compact window, request timeouts, and documented error tuples.
- `SRR.Transport` behaviour with `SRR.Transport.Serial` (`Circuits.UART` optional or `socat` fallback), `SRR.Transport.UDP`, `SRR.Transport.Port`, and `SRR.FakeDevice` for hardware-free testing.
- `SRR.AVR`: Thin optional helpers for `ping/2`, `pin_mode/4`, `gpio_write/4`, `gpio_pulse/3`, `gpio_read/3`, `adc_read/3`, and `pwm_write/4`.
- Shared golden wire vectors in `priv/vectors/vectors.json` synced from `octetta/srr`.
