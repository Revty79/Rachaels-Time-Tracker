import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

const xlsxMime =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

Future<bool> saveFile(String name, Uint8List bytes) async =>
    (await FilePicker.platform.saveFile(
      dialogTitle: 'Choose where to save',
      fileName: name,
      bytes: bytes,
    )) !=
    null;

Future<void> shareWorkbook(
  BuildContext context,
  String filename,
  Uint8List bytes, {
  String? subject,
  String? message,
}) async {
  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null || !box.hasSize
      ? const Rect.fromLTWH(1, 1, 1, 1)
      : box.localToGlobal(Offset.zero) & box.size;
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: xlsxMime, name: filename)],
      fileNameOverrides: [filename],
      subject: subject ?? filename,
      text: message,
      sharePositionOrigin: origin,
    ),
  );
}
