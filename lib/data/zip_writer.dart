// 极简 ZIP 写入器（只用「存储」方式，不压缩）。
//
// 为什么自己写：项目约定不新增第三方依赖，而备份包只要能解开就行，
// 不压缩的 zip 资源管理器、7-Zip、macOS 都能直接打开。
import 'dart:convert';
import 'dart:typed_data';

/// CRC32（ZIP 用的那个多项式）。
class Crc32 {
  static final List<int> _table = _buildTable();

  static List<int> _buildTable() {
    final table = List<int>.filled(256, 0);
    for (var i = 0; i < 256; i++) {
      var c = i;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
      }
      table[i] = c & 0xFFFFFFFF;
    }
    return table;
  }

  static int of(List<int> bytes) {
    var crc = 0xFFFFFFFF;
    for (final b in bytes) {
      crc = _table[(crc ^ b) & 0xFF] ^ (crc >> 8);
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}

class ZipEntryData {
  final String name;
  final List<int> bytes;
  const ZipEntryData(this.name, this.bytes);
}

/// 把若干文件打成一个 zip 字节流。
Uint8List buildZip(List<ZipEntryData> entries) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  final now = DateTime.now();
  final dosTime = ((now.hour & 0x1F) << 11) |
      ((now.minute & 0x3F) << 5) |
      ((now.second ~/ 2) & 0x1F);
  final dosDate = (((now.year - 1980) & 0x7F) << 9) |
      ((now.month & 0x0F) << 5) |
      (now.day & 0x1F);

  for (final entry in entries) {
    final nameBytes = utf8.encode(entry.name);
    final crc = Crc32.of(entry.bytes);
    final offset = out.length;
    final flags = 0x0800; // 文件名是 UTF-8

    final local = ByteData(30);
    local.setUint32(0, 0x04034b50, Endian.little);
    local.setUint16(4, 20, Endian.little);
    local.setUint16(6, flags, Endian.little);
    local.setUint16(8, 0, Endian.little); // 存储，不压缩
    local.setUint16(10, dosTime, Endian.little);
    local.setUint16(12, dosDate, Endian.little);
    local.setUint32(14, crc, Endian.little);
    local.setUint32(18, entry.bytes.length, Endian.little);
    local.setUint32(22, entry.bytes.length, Endian.little);
    local.setUint16(26, nameBytes.length, Endian.little);
    local.setUint16(28, 0, Endian.little);
    out.add(local.buffer.asUint8List());
    out.add(nameBytes);
    out.add(entry.bytes);

    final dir = ByteData(46);
    dir.setUint32(0, 0x02014b50, Endian.little);
    dir.setUint16(4, 20, Endian.little);
    dir.setUint16(6, 20, Endian.little);
    dir.setUint16(8, flags, Endian.little);
    dir.setUint16(10, 0, Endian.little);
    dir.setUint16(12, dosTime, Endian.little);
    dir.setUint16(14, dosDate, Endian.little);
    dir.setUint32(16, crc, Endian.little);
    dir.setUint32(20, entry.bytes.length, Endian.little);
    dir.setUint32(24, entry.bytes.length, Endian.little);
    dir.setUint16(28, nameBytes.length, Endian.little);
    dir.setUint16(30, 0, Endian.little);
    dir.setUint16(32, 0, Endian.little);
    dir.setUint16(34, 0, Endian.little);
    dir.setUint16(36, 0, Endian.little);
    dir.setUint32(38, 0, Endian.little);
    dir.setUint32(42, offset, Endian.little);
    central.add(dir.buffer.asUint8List());
    central.add(nameBytes);
  }

  final cdBytes = central.takeBytes();
  final cdOffset = out.length;
  out.add(cdBytes);

  final end = ByteData(22);
  end.setUint32(0, 0x06054b50, Endian.little);
  end.setUint16(4, 0, Endian.little);
  end.setUint16(6, 0, Endian.little);
  end.setUint16(8, entries.length, Endian.little);
  end.setUint16(10, entries.length, Endian.little);
  end.setUint32(12, cdBytes.length, Endian.little);
  end.setUint32(16, cdOffset, Endian.little);
  end.setUint16(20, 0, Endian.little);
  out.add(end.buffer.asUint8List());

  return out.takeBytes();
}
