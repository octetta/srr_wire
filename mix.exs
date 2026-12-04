defmodule SRRWire.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/octetta/srr_ex"

  def project do
    [
      app: :srr_wire,
      version: @version,
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      description:
        "Elixir client, transports, and COBS/CRC-16 codec for the SRR (Send/Receive/Reply) Wire protocol (32-byte full and 4-byte compact headers).",
      package: package(),
      deps: deps(),
      docs: docs(),
      dialyzer: [plt_add_apps: [:mix]]
    ]
  end

  def application do
    [
      extra_applications: [:logger]
    ]
  end

  defp deps do
    [
      {:circuits_uart, "~> 1.5", optional: true},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:stream_data, "~> 1.1", only: :test}
    ]
  end

  defp package do
    [
      name: "srr_wire",
      licenses: ["MIT"],
      files: ~w(lib priv/vectors mix.exs README.md LICENSE CHANGELOG.md PACKAGING.md guides),
      links: %{
        "GitHub" => @source_url,
        "Changelog" => "#{@source_url}/blob/main/CHANGELOG.md",
        "SRR C Core & Wire Spec" =>
          "https://github.com/octetta/srr/blob/main/docs/SRR_WIRE_PROTOCOL.md"
      }
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      source_url: @source_url,
      extras: [
        "README.md",
        "guides/wire_protocol.md",
        "guides/avr_setup.md",
        "guides/transports.md",
        "guides/troubleshooting.md",
        "CHANGELOG.md",
        "LICENSE"
      ],
      groups_for_modules: [
        Core: [SRR.Wire, SRR.Client],
        Transports: [SRR.Transport, SRR.Transport.UDP, SRR.Transport.Serial, SRR.Transport.Port],
        "Device Profiles & Testing": [SRR.AVR, SRR.FakeDevice]
      ]
    ]
  end
end
