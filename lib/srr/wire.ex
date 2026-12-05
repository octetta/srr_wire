defmodule SRR.Wire do
  @moduledoc """
  Pure-Elixir encoder and decoder for the **SRR Wire v1** binary protocol.

  Supports both wire header profiles transparently on the same stream:

    * **Full profile** (`profile: :full`): 32-byte little-endian header starting with
      `0x31` (magic `"SRR1"` = `0x53525231`), carrying 64-bit `trans_id`, 16-bit
      `service_id` / `operation_id`, `session_id`, `flags`, and `payload_len`.
    * **Compact profile** (`profile: :compact`): 4-byte header starting with
      `0xA0 ||| msg_type` (`0xA1..0xA7`), 8-bit `service_id`, `operation_id`, and
      low 8 bits of `trans_id`.

  Both profiles protect `[header][payload]` with **CRC-16-CCITT (False)** and
  wrap the frame in **COBS** with a trailing `0x00` delimiter for stream transports.
  """

  import Bitwise

  @magic 0x53525231
  @version 1
  @default_max_frame_bytes 4096

  @msg_types %{
    hello: 1,
    request: 2,
    reply: 3,
    error: 4,
    pulse: 5,
    cancel: 6,
    goodbye: 7
  }

  @msg_names Map.new(@msg_types, fn {k, v} -> {v, k} end)

  @type profile :: :full | :compact
  @type msg_type :: :hello | :request | :reply | :error | :pulse | :cancel | :goodbye
  @type decoded_frame :: %{
          profile: profile(),
          type: msg_type(),
          flags: non_neg_integer(),
          service_id: non_neg_integer(),
          operation_id: non_neg_integer(),
          session_id: non_neg_integer(),
          trans_id: non_neg_integer(),
          payload: binary()
        }

  @doc """
  Computes **CRC-16-CCITT (False)** (polynomial `0x1021`, init `0xFFFF`, no reflection).

  ## Examples

      iex> SRR.Wire.crc16("123456789")
      0x29B1

  """
  @spec crc16(binary(), non_neg_integer()) :: non_neg_integer()
  def crc16(data, init_crc \\ 0xFFFF) when is_binary(data) and is_integer(init_crc) do
    do_crc16(data, init_crc &&& 0xFFFF)
  end

  defp do_crc16(<<>>, crc), do: crc

  defp do_crc16(<<byte, rest::binary>>, crc) do
    crc = bxor(crc, byte <<< 8) &&& 0xFFFF

    crc =
      Enum.reduce(0..7, crc, fn _, acc ->
        if (acc &&& 0x8000) != 0 do
          bxor(acc <<< 1, 0x1021) &&& 0xFFFF
        else
          acc <<< 1 &&& 0xFFFF
        end
      end)

    do_crc16(rest, crc)
  end

  @doc """
  Encodes `src` using Consistent Overhead Byte Stuffing (COBS) without a trailing `0x00`.

  ## Examples

      iex> encoded = SRR.Wire.cobs_encode(<<0, 1, 0>>)
      iex> :binary.match(encoded, <<0>>)
      :nomatch
      iex> SRR.Wire.cobs_decode(encoded)
      {:ok, <<0, 1, 0>>}

  """
  @spec cobs_encode(binary()) :: binary()
  def cobs_encode(src) when is_binary(src) do
    cobs_enc_loop(src, [], 1, [])
  end

  defp cobs_enc_loop(<<>>, acc_blocks, code, current) do
    block = [code | Enum.reverse(current)]
    IO.iodata_to_binary(Enum.reverse([block | acc_blocks]))
  end

  defp cobs_enc_loop(<<0, rest::binary>>, acc_blocks, code, current) do
    block = [code | Enum.reverse(current)]
    cobs_enc_loop(rest, [block | acc_blocks], 1, [])
  end

  defp cobs_enc_loop(<<byte, rest::binary>>, acc_blocks, 255, current) do
    block = [255 | Enum.reverse(current)]
    cobs_enc_loop(rest, [block | acc_blocks], 2, [byte])
  end

  defp cobs_enc_loop(<<byte, rest::binary>>, acc_blocks, code, current) do
    cobs_enc_loop(rest, acc_blocks, code + 1, [byte | current])
  end

  @doc """
  Decodes a COBS-encoded packet (without the trailing `0x00` delimiter).
  """
  @spec cobs_decode(binary()) :: {:ok, binary()} | {:error, :malformed_cobs}
  def cobs_decode(<<>>), do: {:error, :malformed_cobs}
  def cobs_decode(src) when is_binary(src), do: cobs_dec_loop(src, [])

  defp cobs_dec_loop(<<>>, acc), do: {:ok, IO.iodata_to_binary(Enum.reverse(acc))}
  defp cobs_dec_loop(<<0, _::binary>>, _acc), do: {:error, :malformed_cobs}

  defp cobs_dec_loop(<<code, rest::binary>>, acc) do
    data_len = code - 1

    if byte_size(rest) < data_len do
      {:error, :malformed_cobs}
    else
      <<chunk::binary-size(^data_len), tail::binary>> = rest
      cobs_dec_chunk(code, chunk, tail, acc)
    end
  end

  defp cobs_dec_chunk(code, chunk, tail, acc) do
    if :binary.match(chunk, <<0>>) != :nomatch do
      {:error, :malformed_cobs}
    else
      next_acc = if code < 255 and tail != <<>>, do: [<<0>>, chunk | acc], else: [chunk | acc]
      cobs_dec_loop(tail, next_acc)
    end
  end

  @doc """
  Encodes the 32-byte little-endian full SRR Wire v1 header.
  """
  @spec encode_header(
          msg_type(),
          non_neg_integer(),
          non_neg_integer(),
          non_neg_integer(),
          non_neg_integer(),
          keyword()
        ) ::
          binary()
  def encode_header(msg_type, service_id, operation_id, trans_id, payload_len, opts \\ []) do
    type_code = Map.fetch!(@msg_types, msg_type)
    flags = Keyword.get(opts, :flags, 0)
    session_id = Keyword.get(opts, :session_id, 1)

    <<@magic::32-little, @version::16-little, type_code::16-little, flags::16-little,
      service_id::16-little, operation_id::16-little, 0::16-little, session_id::32-little,
      trans_id::64-little, payload_len::32-little>>
  end

  @doc """
  Encodes a raw UDP datagram (`32`-byte header + payload, no COBS or CRC-16).
  """
  @spec encode_udp_datagram(
          msg_type(),
          non_neg_integer(),
          non_neg_integer(),
          non_neg_integer(),
          binary(),
          keyword()
        ) ::
          binary()
  def encode_udp_datagram(
        msg_type,
        service_id,
        operation_id,
        trans_id,
        payload \\ <<>>,
        opts \\ []
      )
      when is_binary(payload) do
    body =
      encode_header(msg_type, service_id, operation_id, trans_id, byte_size(payload), opts) <>
        payload

    body <> <<crc16(body)::16-little>>
  end

  @doc """
  Decodes and CRC-verifies a raw `srr_udp` datagram (`32`-byte header + payload + `2`-byte CRC-16).
  """
  @spec decode_udp_datagram(binary()) ::
          {:ok, decoded_frame()} | {:error, :bad_header | :bad_crc | :length_mismatch}
  def decode_udp_datagram(<<hdr::binary-size(32), rest::binary>>) do
    case hdr do
      <<@magic::32-little, @version::16-little, type_code::16-little, flags::16-little,
        service_id::16-little, operation_id::16-little, _reserved::16-little,
        session_id::32-little, trans_id::64-little, payload_len::32-little>>
      when type_code in 1..7 ->
        frame = %{
          profile: :full,
          type: Map.fetch!(@msg_names, type_code),
          flags: flags,
          service_id: service_id,
          operation_id: operation_id,
          session_id: session_id,
          trans_id: trans_id
        }

        verify_udp_payload(hdr, rest, payload_len, frame)

      _ ->
        {:error, :bad_header}
    end
  end

  def decode_udp_datagram(_), do: {:error, :bad_header}

  defp verify_udp_payload(hdr, rest, payload_len, frame) do
    if byte_size(rest) == payload_len + 2 do
      <<data::binary-size(^payload_len), expected_crc::16-little>> = rest

      if crc16(hdr <> data) == expected_crc do
        {:ok, Map.put(frame, :payload, data)}
      else
        {:error, :bad_crc}
      end
    else
      {:error, :length_mismatch}
    end
  end

  @doc """
  Encodes a complete COBS-framed SRR Wire v1 packet with a trailing `0x00` delimiter.

  Options:
    * `:profile` - `:full` (default, 32-byte header) or `:compact` (4-byte header)
    * `:flags` - 16-bit flags (or 8-bit error code for `:error` frames)
    * `:session_id` - 32-bit session ID for `:full` frames (default `1`)

  ## Examples

      iex> frame = SRR.Wire.encode_frame(:request, 1, 3, 1, <<13, 1>>, profile: :compact)
      iex> byte_size(frame)
      10
      iex> packet = binary_part(frame, 0, byte_size(frame) - 1)
      iex> {:ok, decoded} = SRR.Wire.decode_frame(packet)
      iex> {decoded.profile, decoded.service_id, decoded.operation_id, decoded.payload}
      {:compact, 1, 3, <<13, 1>>}

  """
  @spec encode_frame(
          msg_type(),
          non_neg_integer(),
          non_neg_integer(),
          non_neg_integer(),
          binary(),
          keyword()
        ) ::
          binary()
  def encode_frame(msg_type, service_id, operation_id, trans_id, payload \\ <<>>, opts \\ [])
      when is_binary(payload) do
    body =
      case Keyword.get(opts, :profile, :full) do
        :full ->
          encode_header(msg_type, service_id, operation_id, trans_id, byte_size(payload), opts) <>
            payload

        :compact ->
          encode_compact_body(msg_type, service_id, operation_id, trans_id, payload, opts)
      end

    crc = crc16(body)
    raw = body <> <<crc::16-little>>
    cobs_encode(raw) <> <<0>>
  end

  defp encode_compact_body(msg_type, service_id, operation_id, trans_id, payload, opts) do
    if service_id not in 0..255 or operation_id not in 0..255 do
      raise ArgumentError, "compact profile requires service_id and operation_id in 0..255"
    end

    type_code = Map.fetch!(@msg_types, msg_type)
    flags = Keyword.get(opts, :flags, 0)

    compact_payload =
      if msg_type == :error and payload == <<>> do
        <<flags &&& 0xFF::8>>
      else
        payload
      end

    <<0xA::4, type_code::4, service_id::8, operation_id::8, trans_id &&& 0xFF::8,
      compact_payload::binary>>
  end

  @doc """
  Splits a streaming byte buffer on `0x00` delimiters, enforcing `max_frame_bytes`
  and resynchronizing on the next `0x00` if an oversized chunk is encountered.

  Returns `{complete_packets_or_errors, remaining_buffer}` where each item in the
  list is either `{:packet, binary()}` or `{:error, :frame_too_large}`.
  """
  @spec split_packets(binary(), pos_integer()) ::
          {[{:packet, binary()} | {:error, :frame_too_large}], binary()}
  def split_packets(buf, max_frame_bytes \\ @default_max_frame_bytes)
      when is_binary(buf) and is_integer(max_frame_bytes) and max_frame_bytes > 0 do
    do_split(buf, max_frame_bytes, [])
  end

  defp do_split(buf, max_frame_bytes, acc) do
    case :binary.split(buf, <<0>>) do
      [<<>>, rest] ->
        do_split(rest, max_frame_bytes, acc)

      [packet, rest] when byte_size(packet) > max_frame_bytes ->
        do_split(rest, max_frame_bytes, [{:error, :frame_too_large} | acc])

      [packet, rest] ->
        do_split(rest, max_frame_bytes, [{:packet, packet} | acc])

      [incomplete] when byte_size(incomplete) > max_frame_bytes ->
        # Discard oversized incomplete stream and hunt until next 0x00 delimiter
        {Enum.reverse([{:error, :frame_too_large} | acc]), <<>>}

      [incomplete] ->
        {Enum.reverse(acc), incomplete}
    end
  end

  @doc """
  Decodes one COBS packet (without the trailing `0x00` delimiter), auto-detecting
  `:full` vs `:compact` from the first decoded byte and verifying CRC-16-CCITT.
  """
  @spec decode_frame(binary(), keyword()) ::
          {:ok, decoded_frame()}
          | {:error,
             :malformed_cobs | :frame_too_short | :frame_too_large | :bad_crc | :bad_header}
  def decode_frame(cobs_packet, opts \\ []) when is_binary(cobs_packet) do
    max_frame_bytes = Keyword.get(opts, :max_frame_bytes, @default_max_frame_bytes)

    with true <- byte_size(cobs_packet) <= max_frame_bytes || {:error, :frame_too_large},
         {:ok, raw} <- cobs_decode(cobs_packet),
         true <- byte_size(raw) >= 6 || {:error, :frame_too_short},
         body_len = byte_size(raw) - 2,
         <<body::binary-size(^body_len), expected_crc::16-little>> = raw,
         true <- crc16(body) == expected_crc || {:error, :bad_crc} do
      decode_body(body)
    else
      {:error, _} = err -> err
      _ -> {:error, :bad_header}
    end
  end

  defp decode_body(
         <<@magic::32-little, @version::16-little, type_code::16-little, flags::16-little,
           service_id::16-little, operation_id::16-little, _reserved::16-little,
           session_id::32-little, trans_id::64-little, payload_len::32-little, payload::binary>>
       )
       when type_code in 1..7 and byte_size(payload) == payload_len do
    {:ok,
     %{
       profile: :full,
       type: Map.fetch!(@msg_names, type_code),
       flags: flags,
       service_id: service_id,
       operation_id: operation_id,
       session_id: session_id,
       trans_id: trans_id,
       payload: payload
     }}
  end

  defp decode_body(<<0x31, _::binary>> = body) when byte_size(body) < 32 do
    {:error, :frame_too_short}
  end

  defp decode_body(
         <<0xA::4, type_code::4, service_id::8, operation_id::8, tid_lo::8, rest::binary>>
       )
       when type_code in 1..7 do
    {flags, payload} =
      case Map.fetch!(@msg_names, type_code) do
        :error ->
          case rest do
            <<err_code::8, _::binary>> -> {err_code, <<>>}
            <<>> -> {0, <<>>}
          end

        _ ->
          {0, rest}
      end

    {:ok,
     %{
       profile: :compact,
       type: Map.fetch!(@msg_names, type_code),
       flags: flags,
       service_id: service_id,
       operation_id: operation_id,
       session_id: 0,
       trans_id: tid_lo,
       payload: payload
     }}
  end

  defp decode_body(_), do: {:error, :bad_header}
end
