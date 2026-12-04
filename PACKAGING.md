# Packaging Decisions (`srr_wire`)

1. **Package name:** `:srr_wire` on `hex.pm` (`https://hex.pm/api/packages/srr_wire` verified `HTTP 404` / available on 2026-12-04).
2. **Repository:** `octetta/srr_wire` (`~/book/srr_wire`), keeping `octetta/srr` as the C99 core + Wire/IPC spec and `octetta/srr-beam-avr` as the ElixirConf.eu presentation + AVR firmware/Web UI demo.
3. **Module namespace:** `SRR.Wire`, `SRR.Client`, `SRR.Transport` (behaviour), `SRR.Transport.Port`, `SRR.Transport.Serial`, `SRR.Transport.UDP`, `SRR.AVR`, and `SRR.FakeDevice`.
4. **Minimum Elixir / OTP:** `elixir: "~> 1.18"` (OTP `27+`), because the test suite and JSON vector loader use Elixir's built-in `JSON` module (`1.18+`) with zero external JSON dependencies.
5. **Versioning:** `0.1.0` (`0.x` pre-1.0 semantic versioning per Keep a Changelog).
6. **Wire profiles:** Both **Full (32-byte header)** and **Compact (4-byte header)** profiles are already landed in `octetta/srr` (`v0.1.4`), so `0.1.0` ships with `profile: :full | :compact` (default `:full`) and auto-detection on decode from day one.
7. **Serial transport:** `circuits_uart` (`~> 1.5`) is an **optional** dependency (`optional: true`); if absent or configured with `backend: :socat`, `SRR.Transport.Serial` falls back to `socat`. No git dependencies anywhere.
8. **Vendored artifacts:** `scripts/sync_srr.sh` copies `tests/vectors.json` from `../srr` into `priv/vectors/vectors.json` and records the upstream commit in `priv/vectors/SRR_REV` (no git submodules).
