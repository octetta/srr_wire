# Troubleshooting

## Arduino Uno / Nano DTR Auto-Reset
Opening `/dev/ttyACM0` toggles DTR and resets the ATmega328P into the bootloader (~1.5–2 s). Pass `dtr_wait: true` to `SRR.Client.start_link/1` so the client retries `PING` every 250 ms until `"PONG"` arrives.

## Pins `0` and `1` (UART RX / TX)
On ATmega328P, digital pins `0` and `1` carry the serial stream. Calling `pin_mode/4`, `gpio_write/4`, `gpio_read/3`, or `pwm_write/4` on pins `0` or `1` is rejected with `{:error, {:remote_error, 0}}` so the serial link is not wedged.

## Compact ID Range
The compact 4-byte header only encodes `service_id` and `operation_id` in `0..255`. Use `profile: :full` if your service or operation IDs are `>= 256`.
