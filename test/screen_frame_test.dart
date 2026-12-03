import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/remote/screen_frame.dart';

void main() {
  test('分片打包后可按序还原完整帧', () {
    final payload = Uint8List.fromList(List.generate(10000, (i) => i % 256));
    final frame = ScreenFrame(
      sequence: 7,
      timestamp: DateTime(2026, 12, 3),
      width: 1080,
      height: 1920,
      codec: ScreenCodec.h264,
      payload: payload,
    );

    final packets = ScreenFramePacketizer(chunkSize: 3000).split(frame);
    expect(packets.length, 4);

    final reassembler = ScreenFrameReassembler();
    ScreenFrame? recovered;
    for (final packet in packets) {
      recovered = reassembler.add(packet);
    }

    expect(recovered, isNotNull);
    expect(recovered!.sequence, 7);
    expect(recovered.width, 1080);
    expect(recovered.height, 1920);
    expect(recovered.payload, payload);
  });

  test('乱序分片到达时仍能凑齐整帧', () {
    final payload = Uint8List.fromList(List.generate(5000, (i) => i));
    final frame = ScreenFrame(
      sequence: 12,
      timestamp: DateTime.now(),
      width: 640,
      height: 480,
      codec: ScreenCodec.h264,
      payload: payload,
    );

    final packets = ScreenFramePacketizer(chunkSize: 2000).split(frame);
    final reassembler = ScreenFrameReassembler();
    ScreenFrame? recovered;

    recovered = reassembler.add(packets[1]);
    expect(recovered, isNull);
    recovered = reassembler.add(packets[2]);
    expect(recovered, isNull);
    recovered = reassembler.add(packets[0]);

    expect(recovered, isNotNull);
    expect(recovered!.payload, payload);
  });

  test('空载荷帧也能生成单分片并完成重组', () {
    final frame = ScreenFrame(
      sequence: 1,
      timestamp: DateTime.now(),
      width: 320,
      height: 240,
      codec: ScreenCodec.h264,
      payload: Uint8List(0),
    );

    final packets = ScreenFramePacketizer().split(frame);
    expect(packets.single.payload, isEmpty);

    final recovered = ScreenFrameReassembler().add(packets.single);
    expect(recovered, isNotNull);
    expect(recovered!.payload, isEmpty);
  });
}
