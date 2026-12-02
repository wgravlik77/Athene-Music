import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

Future<String> readPickedText(
  PlatformFile file, {
  required int maxMegabytes,
}) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in file.readAsByteStream()) {
    if (bytes.length + chunk.length > maxMegabytes * 1024 * 1024) {
      throw FormatException('Choose a file under $maxMegabytes MB.');
    }
    bytes.add(chunk);
  }
  return utf8.decode(bytes.takeBytes());
}
