import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

const xlsxMime =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

Future<String?> saveFile(String name, Uint8List bytes) =>
    FilePicker.platform.saveFile(
      dialogTitle: 'Choose where to save',
      fileName: name,
      bytes: bytes,
    );

String fileSaveLocation(String saved) {
  if (!Platform.isAndroid) return saved;
  const internalStorage = '/document/primary:';
  if (saved.startsWith(internalStorage)) {
    return 'Internal storage/${saved.substring(internalStorage.length)}';
  }
  return 'the folder you chose';
}

Future<bool> openSpreadsheet(String file) => launchUrl(
  Uri.file(file, windows: true),
  mode: LaunchMode.externalApplication,
);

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
