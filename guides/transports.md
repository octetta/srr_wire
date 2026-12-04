# Transports

`SRR.Client` delegates byte I/O to any module implementing `SRR.Transport`:

- **`SRR.FakeDevice`**: In-process `GenServer` implementing the AVR I/O service over real COBS + CRC-16 frames. Ideal for unit tests and docs.
- **`SRR.Transport.Serial`**: Uses `Circuits.UART` when `:circuits_uart` is installed (`backend: :auto`), or falls back to `socat` (`backend: :socat`).
- **`SRR.Transport.UDP`**: Sends and receives raw `32 B` header + payload datagrams (`srr_udp`).
- **`SRR.Transport.Port`**: Spawns an external executable (e.g. a POSIX C simulator) over stdin/stdout.
