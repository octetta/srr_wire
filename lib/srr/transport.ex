defmodule SRR.Transport do
  @moduledoc """
  Behaviour for byte-stream and datagram transports used by `SRR.Client`.

  Implementations deliver incoming data to the owning `SRR.Client` process as
  `{:srr_transport_data, binary()}` messages (or `{:srr_transport_closed, reason}`).
  """

  @type state :: term()

  @callback open(opts :: keyword(), owner :: pid()) :: {:ok, state()} | {:error, term()}
  @callback send_bytes(state(), iodata()) :: :ok | {:error, term()}
  @callback close(state()) :: :ok
  @callback framing() :: :cobs | :datagram
end
