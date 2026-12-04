defmodule SRR.WireTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias SRR.Wire

  doctest SRR.Wire

  @vectors_path Path.expand("../priv/vectors/vectors.json", __DIR__)

  test "golden vectors from priv/vectors/vectors.json match encode_frame and decode_frame" do
    vectors = @vectors_path |> File.read!() |> JSON.decode!()
    assert length(vectors) == 8

    msg_atom = %{2 => :request, 3 => :reply, 4 => :error, 5 => :pulse}

    for v <- vectors do
      profile = String.to_existing_atom(v["profile"])
      type = Map.fetch!(msg_atom, v["msg_type"])
      payload = Base.decode16!(v["payload_hex"], case: :mixed)
      expected_wire = Base.decode16!(v["wire_hex"], case: :mixed)

      encoded =
        Wire.encode_frame(type, v["service_id"], v["operation_id"], v["trans_id"], payload,
          profile: profile,
          flags: v["flags"],
          session_id: v["session_id"]
        )

      assert encoded == expected_wire
      assert byte_size(encoded) == v["wire_bytes"]

      packet = binary_part(encoded, 0, byte_size(encoded) - 1)
      assert {:ok, decoded} = Wire.decode_frame(packet)
      assert decoded.profile == profile
      assert decoded.type == type
      assert decoded.flags == v["flags"]
      assert decoded.payload == payload
    end
  end

  test "decoder enforces max_frame_bytes, rejects truncated/bad CRC, and resyncs on 0x00" do
    oversized = :binary.copy(<<0x55>>, 40) <> <<0>>
    valid = Wire.encode_frame(:request, 1, 3, 7, <<13, 1>>, profile: :compact)

    {items, rest} = Wire.split_packets(oversized <> valid, 32)
    assert rest == <<>>
    assert [{:error, :frame_too_large}, {:packet, pkt}] = items
    assert {:ok, %{profile: :compact, trans_id: 7, payload: <<13, 1>>}} = Wire.decode_frame(pkt)

    assert {:error, :frame_too_large} =
             Wire.decode_frame(:binary.copy(<<1>>, 33), max_frame_bytes: 32)

    assert {:error, :frame_too_short} = Wire.decode_frame(Wire.cobs_encode(<<0xA2, 1, 2>>))

    assert {:error, :bad_crc} =
             Wire.decode_frame(binary_part(pkt, 0, byte_size(pkt) - 1) <> <<0xFF>>)
  end

  property "COBS round-trips arbitrary binaries with zero embedded 0x00 bytes" do
    check all(bin <- binary()) do
      enc = Wire.cobs_encode(bin)
      assert :binary.match(enc, <<0>>) == :nomatch
      assert {:ok, ^bin} = Wire.cobs_decode(enc)
    end
  end

  property "full and compact wire frames round-trip" do
    check all(
            profile <- member_of([:full, :compact]),
            type <- member_of([:request, :reply, :pulse]),
            svc <- integer(0..255),
            op <- integer(0..255),
            tid <- integer(0..255),
            payload <- binary(max_length: 64)
          ) do
      frame = Wire.encode_frame(type, svc, op, tid, payload, profile: profile)
      assert binary_part(frame, byte_size(frame) - 1, 1) == <<0>>
      packet = binary_part(frame, 0, byte_size(frame) - 1)

      assert {:ok, decoded} = Wire.decode_frame(packet)
      assert decoded.profile == profile
      assert decoded.type == type
      assert decoded.service_id == svc
      assert decoded.operation_id == op
      assert decoded.trans_id == tid
      assert decoded.payload == payload
    end
  end

  property "decode_frame never crashes on arbitrary bytes" do
    check all(bytes <- binary(max_length: 128)) do
      case Wire.decode_frame(bytes) do
        {:ok, _frame} -> :ok
        {:error, reason} when is_atom(reason) -> :ok
      end
    end
  end
end
