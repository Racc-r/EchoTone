import 'dart:convert';
import 'dart:typed_data';

enum ScreenCodec {
  h264;

  static ScreenCodec fromName(String? name) => ScreenCodec.h264;

  String get wireName => 'h264';
}

/// 一屏编码后的画面帧。
class ScreenFrame {
  ScreenFrame({
    required this.sequence,
    required this.timestamp,
    required this.width,
    required this.height,
    required this.codec,
    required this.payload,
    this.codecConfig = false,
  });

  final int sequence;
  final DateTime timestamp;
  final int width;
  final int height;
  final ScreenCodec codec;
  final Uint8List payload;
  final bool codecConfig;
}

/// 线上传输的分片。
class ScreenFramePacket {
  ScreenFramePacket({
    required this.sequence,
    required this.partIndex,
    required this.partCount,
    required this.width,
    required this.height,
    required this.codec,
    required this.payload,
    this.codecConfig = false,
  });

  final int sequence;
  final int partIndex;
  final int partCount;
  final int width;
  final int height;
  final ScreenCodec codec;
  final Uint8List payload;
  final bool codecConfig;

  Map<String, dynamic> toHeader() => {
        'type': 'frame',
        'sequence': sequence,
        'partIndex': partIndex,
        'partCount': partCount,
        'width': width,
        'height': height,
        'codec': codec.wireName,
        'codecConfig': codecConfig,
        'payloadSize': payload.length,
      };
}

/// 将大帧切成固定大小分片。
class ScreenFramePacketizer {
  ScreenFramePacketizer({this.chunkSize = 64 * 1024});

  final int chunkSize;

  List<ScreenFramePacket> split(ScreenFrame frame) {
    final payload = frame.payload;
    final partCount = payload.isEmpty ? 1 : (payload.length / chunkSize).ceil();
    return List<ScreenFramePacket>.generate(partCount, (index) {
      final start = index * chunkSize;
      final end = (start + chunkSize).clamp(0, payload.length);
      return ScreenFramePacket(
        sequence: frame.sequence,
        partIndex: index,
        partCount: partCount,
        width: frame.width,
        height: frame.height,
        codec: frame.codec,
        payload: Uint8List.fromList(payload.sublist(start, end)),
        codecConfig: frame.codecConfig,
      );
    });
  }
}

/// 按帧序号收集分片；完整后还原一帧。
class ScreenFrameReassembler {
  final Map<int, List<Uint8List?>> _parts = <int, List<Uint8List?>>{};
  final Map<int, ({int width, int height, ScreenCodec codec, bool codecConfig})>
      _meta =
      <int, ({int width, int height, ScreenCodec codec, bool codecConfig})>{};

  ScreenFrame? add(ScreenFramePacket packet) {
    var parts = _parts.putIfAbsent(
      packet.sequence,
      () => List<Uint8List?>.filled(packet.partCount, null),
    );
    if (parts.length != packet.partCount) {
      parts = List<Uint8List?>.filled(packet.partCount, null);
      _parts[packet.sequence] = parts;
    }
    _meta[packet.sequence] = (
      width: packet.width,
      height: packet.height,
      codec: packet.codec,
      codecConfig: packet.codecConfig,
    );
    parts[packet.partIndex] = packet.payload;
    if (parts.length != packet.partCount || parts.any((part) => part == null)) {
      return null;
    }

    final meta = _meta.remove(packet.sequence)!;
    final buffer = BytesBuilder();
    for (final part in parts) {
      buffer.add(part!);
    }
    _parts.remove(packet.sequence);
    return ScreenFrame(
      sequence: packet.sequence,
      timestamp: DateTime.now(),
      width: meta.width,
      height: meta.height,
      codec: meta.codec,
      payload: buffer.toBytes(),
      codecConfig: meta.codecConfig,
    );
  }

  void reset() {
    _parts.clear();
    _meta.clear();
  }
}

String codecWireName(ScreenCodec codec) => codec.wireName;

ScreenCodec codecFromWire(String? name) => ScreenCodec.fromName(name);

Uint8List jsonEncodeHeader(Map<String, dynamic> header) =>
    utf8.encode(jsonEncode(header));
