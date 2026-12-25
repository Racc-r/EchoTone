import 'dart:convert';
import 'dart:typed_data';

/// 投屏帧编码类型。当前闭环先承接 H.264；后续可按需扩展 VP8/HEVC。
enum ScreenCodec {
  h264;

  static ScreenCodec fromName(String? name) => ScreenCodec.h264;

  String get wireName => switch (this) {
        ScreenCodec.h264 => 'h264',
      };
}

/// 一屏编码后的画面帧。[payload] 为编码器输出的整帧码流，不在这里做分片解压。
class ScreenFrame {
  final int sequence;
  final DateTime timestamp;
  final int width;
  final int height;
  final ScreenCodec codec;
  final Uint8List payload;

  /// H.264 SPS/PPS 等解码器初始化数据。它不是普通视频帧，
  /// 主控端必须以 MediaCodec BUFFER_FLAG_CODEC_CONFIG 送入解码器。
  final bool codecConfig;

  ScreenFrame({
    required this.sequence,
    required this.timestamp,
    required this.width,
    required this.height,
    required this.codec,
    required this.payload,
    this.codecConfig = false,
  });
}

/// 线上传输的分片。分片只保留重排所需的元数据，画面载荷放在 [payload]。
class ScreenFramePacket {
  final int sequence;
  final int partIndex;
  final int partCount;
  final int width;
  final int height;
  final ScreenCodec codec;
  final Uint8List payload;
  final bool codecConfig;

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

/// 将大帧切成固定大小分片，避免一帧画面一次性占用 Socket 写入缓冲。
class ScreenFramePacketizer {
  final int chunkSize;

  ScreenFramePacketizer({this.chunkSize = 64 * 1024});

  List<ScreenFramePacket> split(ScreenFrame frame) {
    final payload = frame.payload;
    final partCount = payload.isEmpty ? 1 : (payload.length / chunkSize).ceil();
    final packets = <ScreenFramePacket>[];

    for (var index = 0; index < partCount; index++) {
      final start = index * chunkSize;
      final end = (start + chunkSize).clamp(0, payload.length);
      packets.add(
        ScreenFramePacket(
          sequence: frame.sequence,
          partIndex: index,
          partCount: partCount,
          width: frame.width,
          height: frame.height,
          codec: frame.codec,
          payload: Uint8List.fromList(payload.sublist(start, end)),
          codecConfig: frame.codecConfig,
        ),
      );
    }
    return packets;
  }
}

/// 按帧序号收集分片；完整后还原一帧。TCP 有序传输下分片按序到达，
/// 这里仍保留序号/槽位校验，便于后续切换 UDP 或处理乱序补偿。
class ScreenFrameReassembler {
  final Map<int, List<Uint8List?>> _parts = <int, List<Uint8List?>>{};
  final Map<int, int> _partCounts = <int, int>{};
  final Map<int,
      ({int width, int height, ScreenCodec codec, bool codecConfig})> _meta =
      <int, ({int width, int height, ScreenCodec codec, bool codecConfig})>{};

  ScreenFrame? add(ScreenFramePacket packet) {
    final parts = _parts.putIfAbsent(
      packet.sequence,
      () => List<Uint8List?>.filled(packet.partCount, null),
    );
    if (parts.length != packet.partCount) {
      parts
        ..clear()
        ..addAll(List<Uint8List?>.filled(packet.partCount, null));
    }
    _partCounts[packet.sequence] = packet.partCount;
    _meta[packet.sequence] = (
      width: packet.width,
      height: packet.height,
      codec: packet.codec,
      codecConfig: packet.codecConfig,
    );
    parts[packet.partIndex] = packet.payload;

    final expected = packet.partCount;
    if (parts.length != expected || parts.any((part) => part == null)) {
      return null;
    }

    final meta = _meta.remove(packet.sequence)!;
    final buffer = BytesBuilder();
    for (final part in parts) {
      buffer.add(part!);
    }
    _parts.remove(packet.sequence);
    _partCounts.remove(packet.sequence);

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
    _partCounts.clear();
    _meta.clear();
  }
}

String codecWireName(ScreenCodec codec) => codec.wireName;

ScreenCodec codecFromWire(String? name) => ScreenCodec.fromName(name);

Uint8List jsonEncodeHeader(Map<String, dynamic> header) =>
    utf8.encode(jsonEncode(header));
