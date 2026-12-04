# Arduino / AVR Firmware Setup

The C99 firmware lives in [`octetta/srr`](https://github.com/octetta/srr) (`srr_tiny` + `srr_wire`) with a canonical Arduino SDK sketch in [`octetta/srr-beam-avr`](https://github.com/octetta/srr-beam-avr).

This package vendors the canonical golden vectors in `priv/vectors/vectors.json` (pinned in `priv/vectors/SRR_REV`).

For an ATmega328P (Arduino Uno / Nano, 2 KB SRAM / 32 KB Flash), compile the firmware with:

```text
-DSRR_TINY_SERVER_ONLY -DSRR_TINY_MAX_PAYLOAD=16 -DSRR_TINY_MAX_SERVICES=1 -DSRR_WIRE_COMPACT_ONLY
```

Measured with `avr-gcc 7.3.0 -mmcu=atmega328p -Os`: `126 B` endpoint static RAM, `173 B` peak call-chain stack, and `4,122 B` (12%) flash for the full Arduino Uno sketch.
