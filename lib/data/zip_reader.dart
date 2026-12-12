// 极简 ZIP 读取器：支持「存储」和「deflate」两种方式。
//
// 用来还原备份包。自己解压是为了不引入第三方依赖；
// deflate 用 dart:io 自带的 ZLibCodec(raw: true)，不额外依赖。
import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

class ZipArchiveEntry {
  final String name;
  final Uint8List bytes;
  const ZipArchiveEntry(this.name, this.bytes);
}

/// 解析 zip。解析不了时抛 [FormatException]。
List<ZipArchiveEntry> readZip(Uint8List data) {
  final endOffset = _findEndOfCentralDirectory(data);
  if (endOffset < 0) {
    throw const FormatException('不是有效的 zip 文件');
  }
  final view = ByteData.sublistView(data);
  final total = view.getUint16(endOffset + 10, Endian.little);
  var offset = view.getUint32(endOffset + 16, Endian.little);

  final result = <ZipArchiveEntry>[];
  for (var i = 0; i < total; i++) {
    if (offset + 46 > data.length) break;
    if (view.getUint32(offset, Endian.little) != 0x02014b50) break;

    final method = view.getUint16(offset + 10, Endian.little);
    final compSize = view.getUint32(offset + 20, Endian.little);
    final nameLen = view.getUint16(offset + 28, Endian.little);
    final extraLen = view.getUint16(offset + 30, Endian.little);
    final commentLen = view.getUint16(offset + 32, Endian.little);
    final localOffset = view.getUint32(offset + 42, Endian.little);
    final name =
        utf8.decode(data.sublist(offset + 46, offset + 46 + nameLen), allowMalformed: true);

    // 本地头里的文件名/扩展区长度可能和中央目录不同，以本地头为准
    final localNameLen = view.getUint16(localOffset + 26, Endian.little);
    final localExtraLen = view.getUint16(localOffset + 28, Endian.little);
    final dataStart = localOffset + 30 + localNameLen + localExtraLen;
    final raw = data.sublist(dataStart, dataStart + compSize);

    Uint8List payload;
    if (method == 0) {
      payload = Uint8List.fromList(raw);
    } else if (method == 8) {
      payload = Uint8List.fromList(ZLibCodec(raw: true).decode(raw));
    } else {
      throw FormatException('不支持的压缩方式：$method');
    }

    if (!name.endsWith('/')) result.add(ZipArchiveEntry(name, payload));
    offset += 46 + nameLen + extraLen + commentLen;
  }
  return result;
}

int _findEndOfCentralDirectory(Uint8List data) {
  final min = 22;
  if (data.length < min) return -1;
  final start = data.length - min;
  final stop = data.length - 66000 > 0 ? data.length - 66000 : 0;
  for (var i = start; i >= stop; i--) {
    if (data[i] == 0x50 &&
        data[i + 1] == 0x4b &&
        data[i + 2] == 0x05 &&
        data[i + 3] == 0x06) {
      return i;
    }
  }
  return -1;
}
