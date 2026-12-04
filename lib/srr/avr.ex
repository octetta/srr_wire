defmodule SRR.AVR do
  @moduledoc """
  Thin, optional helper functions for the canonical AVR Arduino I/O service (`service_id = 1`).

  All operations are built on top of `SRR.Client.request/5` and `SRR.Client.pulse/4`:

    * `0x01` `PING` -> `"PONG"`
    * `0x02` `PIN_MODE` (`<<pin, mode>>`)
    * `0x03` `GPIO_WRITE` (`<<pin, val>>`, also supports `PULSE`)
    * `0x04` `GPIO_READ` (`<<pin>>` -> `<<pin, val>>`)
    * `0x05` `ADC_READ` (`<<ch>>` -> `<<ch, raw::16-little>>`)
    * `0x06` `PWM_WRITE` (`<<pin, duty>>`)

  """

  alias SRR.Client

  @service_io 1
  @op_ping 0x01
  @op_pin_mode 0x02
  @op_gpio_write 0x03
  @op_gpio_read 0x04
  @op_adc_read 0x05
  @op_pwm_write 0x06

  @type pin_mode :: :input | :output | :input_pullup

  @doc "Pings the AVR endpoint (`\"PONG\"`)."
  @spec ping(GenServer.server(), timeout()) :: {:ok, binary()} | {:error, term()}
  def ping(client, timeout \\ 2_000) do
    Client.request(client, @service_io, @op_ping, <<>>, timeout)
  end

  @doc "Sets `pin` mode (`:input`, `:output`, or `:input_pullup`)."
  @spec pin_mode(GenServer.server(), non_neg_integer(), pin_mode(), timeout()) ::
          :ok | {:error, term()}
  def pin_mode(client, pin, mode, timeout \\ 2_000) do
    mode_byte =
      case mode do
        :input -> 0
        :output -> 1
        :input_pullup -> 2
      end

    case Client.request(client, @service_io, @op_pin_mode, <<pin::8, mode_byte::8>>, timeout) do
      {:ok, <<^pin::8, ^mode_byte::8>>} -> :ok
      {:ok, other} -> {:error, {:unexpected_reply, other}}
      err -> err
    end
  end

  @doc "Sets digital `pin` to `0`, `1`, `false`, or `true`."
  @spec gpio_write(GenServer.server(), non_neg_integer(), 0 | 1 | boolean(), timeout()) ::
          :ok | {:error, term()}
  def gpio_write(client, pin, val, timeout \\ 2_000) do
    v = normalize_bit(val)

    case Client.request(client, @service_io, @op_gpio_write, <<pin::8, v::8>>, timeout) do
      {:ok, <<^pin::8, ^v::8>>} -> :ok
      {:ok, other} -> {:error, {:unexpected_reply, other}}
      err -> err
    end
  end

  @doc "Sends a one-way `SRR_WIRE_PULSE` to set digital `pin` without waiting for a reply."
  @spec gpio_pulse(GenServer.server(), non_neg_integer(), 0 | 1 | boolean()) :: :ok
  def gpio_pulse(client, pin, val) do
    v = normalize_bit(val)
    Client.pulse(client, @service_io, @op_gpio_write, <<pin::8, v::8>>)
  end

  @doc "Reads digital `pin` (`{:ok, 0 | 1}`)."
  @spec gpio_read(GenServer.server(), non_neg_integer(), timeout()) ::
          {:ok, 0 | 1} | {:error, term()}
  def gpio_read(client, pin, timeout \\ 2_000) do
    case Client.request(client, @service_io, @op_gpio_read, <<pin::8>>, timeout) do
      {:ok, <<^pin::8, v::8>>} -> {:ok, if(v == 0, do: 0, else: 1)}
      {:ok, other} -> {:error, {:unexpected_reply, other}}
      err -> err
    end
  end

  @doc "Reads 10-bit ADC channel `ch` (`{:ok, 0..1023}`)."
  @spec adc_read(GenServer.server(), non_neg_integer(), timeout()) ::
          {:ok, non_neg_integer()} | {:error, term()}
  def adc_read(client, ch, timeout \\ 2_000) do
    case Client.request(client, @service_io, @op_adc_read, <<ch::8>>, timeout) do
      {:ok, <<^ch::8, raw::16-little>>} -> {:ok, raw}
      {:ok, other} -> {:error, {:unexpected_reply, other}}
      err -> err
    end
  end

  @doc "Writes 8-bit PWM duty cycle (`0..255`) to `pin`."
  @spec pwm_write(GenServer.server(), non_neg_integer(), non_neg_integer(), timeout()) ::
          :ok | {:error, term()}
  def pwm_write(client, pin, duty, timeout \\ 2_000) when duty in 0..255 do
    case Client.request(client, @service_io, @op_pwm_write, <<pin::8, duty::8>>, timeout) do
      {:ok, <<^pin::8, ^duty::8>>} -> :ok
      {:ok, other} -> {:error, {:unexpected_reply, other}}
      err -> err
    end
  end

  defp normalize_bit(true), do: 1
  defp normalize_bit(false), do: 0
  defp normalize_bit(0), do: 0
  defp normalize_bit(n) when is_integer(n), do: 1
end
