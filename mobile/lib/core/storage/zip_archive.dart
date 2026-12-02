import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class ZipArchiveEntry {
  final String name;
  final Uint8List bytes;

  const ZipArchiveEntry({
    required this.name,
    required this.bytes,
  });
}

/// Minimal pure-Dart PKZIP encoder/decoder using RFC 1951 raw Deflate via dart:io.
class ZipArchive {
  static const int _localFileHeaderSig = 0x04034b50;
  static const int _centralDirHeaderSig = 0x02014b50;
  static const int _eocdSig = 0x06054b50;
  static const int _utf8Flag = 0x0800;

  static final List<int> _crc32Table = List<int>.generate(256, (i) {
    var c = i;
    for (var j = 0; j < 8; j++) {
      c = (c & 1) != 0 ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    }
    return c;
  }, growable: false);

  static int crc32(Uint8List data) {
    var crc = 0xffffffff;
    for (final b in data) {
      crc = _crc32Table[(crc ^ b) & 0xff] ^ (crc >>> 8);
    }
    return (crc ^ 0xffffffff) & 0xffffffff;
  }

  static void _validateEntryName(String name, {bool allowDirectory = false}) {
    if (name.isEmpty) {
      throw const FormatException('ZIP entry name must not be empty');
    }
    if (name.contains('\x00') ||
        name.contains('\\') ||
        name.contains(':') ||
        name.startsWith('/')) {
      throw FormatException('Unsafe ZIP entry path: $name');
    }
    final check =
        allowDirectory && name.endsWith('/') ? name.substring(0, name.length - 1) : name;
    if (check.isEmpty) {
      throw FormatException('Unsafe ZIP entry path: $name');
    }
    for (final segment in check.split('/')) {
      if (segment.isEmpty || segment == '.' || segment == '..') {
        throw FormatException('Unsafe ZIP entry path segment in: $name');
      }
    }
  }

  static Uint8List encode(List<ZipArchiveEntry> entries) {
    final deflate = ZLibCodec(raw: true);
    final out = BytesBuilder(copy: false);
    final centralDir = BytesBuilder(copy: false);
    final seenNames = <String>{};

    for (final entry in entries) {
      _validateEntryName(entry.name);
      if (!seenNames.add(entry.name)) {
        throw FormatException('Duplicate ZIP entry: ${entry.name}');
      }

      final nameBytes = utf8.encode(entry.name);
      final rawBytes = entry.bytes;
      final compressed = Uint8List.fromList(deflate.encode(rawBytes));
      final useDeflate = compressed.length < rawBytes.length;
      final method = useDeflate ? 8 : 0;
      final payload = useDeflate ? compressed : rawBytes;
      final checksum = crc32(rawBytes);
      final localOffset = out.length;

      final lf = ByteData(30);
      lf.setUint32(0, _localFileHeaderSig, Endian.little);
      lf.setUint16(4, 20, Endian.little);
      lf.setUint16(6, _utf8Flag, Endian.little);
      lf.setUint16(8, method, Endian.little);
      lf.setUint16(10, 0, Endian.little);
      lf.setUint16(12, 0x5421, Endian.little);
      lf.setUint32(14, checksum, Endian.little);
      lf.setUint32(18, payload.length, Endian.little);
      lf.setUint32(22, rawBytes.length, Endian.little);
      lf.setUint16(26, nameBytes.length, Endian.little);
      lf.setUint16(28, 0, Endian.little);

      out.add(lf.buffer.asUint8List());
      out.add(nameBytes);
      out.add(payload);

      final cd = ByteData(46);
      cd.setUint32(0, _centralDirHeaderSig, Endian.little);
      cd.setUint16(4, 20, Endian.little);
      cd.setUint16(6, 20, Endian.little);
      cd.setUint16(8, _utf8Flag, Endian.little);
      cd.setUint16(10, method, Endian.little);
      cd.setUint16(12, 0, Endian.little);
      cd.setUint16(14, 0x5421, Endian.little);
      cd.setUint32(16, checksum, Endian.little);
      cd.setUint32(20, payload.length, Endian.little);
      cd.setUint32(24, rawBytes.length, Endian.little);
      cd.setUint16(28, nameBytes.length, Endian.little);
      cd.setUint16(30, 0, Endian.little);
      cd.setUint16(32, 0, Endian.little);
      cd.setUint16(34, 0, Endian.little);
      cd.setUint16(36, 0, Endian.little);
      cd.setUint32(38, 0, Endian.little);
      cd.setUint32(42, localOffset, Endian.little);

      centralDir.add(cd.buffer.asUint8List());
      centralDir.add(nameBytes);
    }

    final cdOffset = out.length;
    final cdBytes = centralDir.toBytes();
    out.add(cdBytes);

    final eocd = ByteData(22);
    eocd.setUint32(0, _eocdSig, Endian.little);
    eocd.setUint16(4, 0, Endian.little);
    eocd.setUint16(6, 0, Endian.little);
    eocd.setUint16(8, entries.length, Endian.little);
    eocd.setUint16(10, entries.length, Endian.little);
    eocd.setUint32(12, cdBytes.length, Endian.little);
    eocd.setUint32(16, cdOffset, Endian.little);
    eocd.setUint16(20, 0, Endian.little);
    out.add(eocd.buffer.asUint8List());

    return out.toBytes();
  }

  static List<ZipArchiveEntry> decode(
    Uint8List bytes, {
    int maxEntries = 2000,
    int maxEntryBytes = 16 * 1024 * 1024,
    int maxTotalBytes = 128 * 1024 * 1024,
  }) {
    if (bytes.length < 22) {
      throw const FormatException('Invalid ZIP archive: too short');
    }

    final bd = ByteData.sublistView(bytes);
    final minOffset = bytes.length - 22 - 65535;
    final searchStart = minOffset > 0 ? minOffset : 0;
    int eocdOffset = -1;
    for (int i = bytes.length - 22; i >= searchStart; i--) {
      if (bd.getUint32(i, Endian.little) == _eocdSig) {
        final commentLen = bd.getUint16(i + 20, Endian.little);
        if (i + 22 + commentLen == bytes.length) {
          eocdOffset = i;
          break;
        }
      }
    }
    if (eocdOffset < 0) {
      throw const FormatException('Invalid ZIP archive: EOCD header not found');
    }

    final diskNum = bd.getUint16(eocdOffset + 4, Endian.little);
    final cdDisk = bd.getUint16(eocdOffset + 6, Endian.little);
    final entriesOnDisk = bd.getUint16(eocdOffset + 8, Endian.little);
    final totalEntries = bd.getUint16(eocdOffset + 10, Endian.little);
    final cdSize = bd.getUint32(eocdOffset + 12, Endian.little);
    final cdOffset = bd.getUint32(eocdOffset + 16, Endian.little);

    if (diskNum != 0 || cdDisk != 0 || entriesOnDisk != totalEntries) {
      throw const FormatException('Multi-disk ZIP archives are not supported');
    }
    if (totalEntries > maxEntries) {
      throw FormatException('ZIP archive exceeds max entry count ($maxEntries)');
    }
    if (cdOffset + cdSize > eocdOffset) {
      throw const FormatException('Corrupt ZIP central directory bounds');
    }

    final inflate = ZLibCodec(raw: true);
    final entries = <ZipArchiveEntry>[];
    final seenNames = <String>{};
    int cursor = cdOffset;
    int totalDecodedBytes = 0;

    for (int i = 0; i < totalEntries; i++) {
      if (cursor + 46 > cdOffset + cdSize) {
        throw const FormatException('Truncated ZIP central directory entry');
      }
      if (bd.getUint32(cursor, Endian.little) != _centralDirHeaderSig) {
        throw const FormatException('Invalid ZIP central directory signature');
      }

      final flags = bd.getUint16(cursor + 8, Endian.little);
      final method = bd.getUint16(cursor + 10, Endian.little);
      final expectedCrc = bd.getUint32(cursor + 16, Endian.little);
      final compSize = bd.getUint32(cursor + 20, Endian.little);
      final uncompSize = bd.getUint32(cursor + 24, Endian.little);
      final nameLen = bd.getUint16(cursor + 28, Endian.little);
      final extraLen = bd.getUint16(cursor + 30, Endian.little);
      final commentLen = bd.getUint16(cursor + 32, Endian.little);
      final localOffset = bd.getUint32(cursor + 42, Endian.little);

      final nameStart = cursor + 46;
      final nextCursor = nameStart + nameLen + extraLen + commentLen;
      if (nextCursor > cdOffset + cdSize) {
        throw const FormatException('Truncated ZIP entry metadata');
      }

      if ((flags & 0x01) != 0) {
        throw const FormatException('Encrypted ZIP entries are not supported');
      }
      if (method != 0 && method != 8) {
        throw FormatException('Unsupported ZIP compression method: $method');
      }
      if (uncompSize > maxEntryBytes) {
        throw FormatException('ZIP entry exceeds max size ($maxEntryBytes bytes)');
      }
      if (totalDecodedBytes + uncompSize > maxTotalBytes) {
        throw FormatException('ZIP archive exceeds max uncompressed size ($maxTotalBytes bytes)');
      }

      final nameBytes = bytes.sublist(nameStart, nameStart + nameLen);
      final name = utf8.decode(nameBytes);
      _validateEntryName(name, allowDirectory: true);

      cursor = nextCursor;
      if (name.endsWith('/') && uncompSize == 0) {
        continue;
      }
      _validateEntryName(name);
      if (!seenNames.add(name)) {
        throw FormatException('Duplicate ZIP entry: $name');
      }

      if (localOffset + 30 > cdOffset) {
        throw const FormatException('Invalid ZIP local file header offset');
      }
      if (bd.getUint32(localOffset, Endian.little) != _localFileHeaderSig) {
        throw const FormatException('Invalid ZIP local file header signature');
      }

      final lfNameLen = bd.getUint16(localOffset + 26, Endian.little);
      final lfExtraLen = bd.getUint16(localOffset + 28, Endian.little);
      final dataStart = localOffset + 30 + lfNameLen + lfExtraLen;
      final dataEnd = dataStart + compSize;
      if (dataEnd > cdOffset) {
        throw const FormatException('Truncated ZIP entry payload');
      }

      final compressedSlice = Uint8List.sublistView(bytes, dataStart, dataEnd);
      final Uint8List decoded;
      if (method == 0) {
        if (compressedSlice.length != uncompSize) {
          throw FormatException('Stored ZIP entry size mismatch for $name');
        }
        decoded = Uint8List.fromList(compressedSlice);
      } else {
        decoded = Uint8List.fromList(inflate.decode(compressedSlice));
        if (decoded.length > maxEntryBytes ||
            decoded.length != uncompSize ||
            totalDecodedBytes + decoded.length > maxTotalBytes) {
          throw FormatException('ZIP entry size mismatch or limit exceeded for $name');
        }
      }

      if (crc32(decoded) != expectedCrc) {
        throw FormatException('ZIP CRC32 mismatch for $name');
      }

      totalDecodedBytes += decoded.length;
      entries.add(ZipArchiveEntry(name: name, bytes: decoded));
    }

    return entries;
  }
}
