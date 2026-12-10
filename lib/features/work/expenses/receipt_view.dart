import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

Future<Uint8List?> pickReceipt(BuildContext context) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.camera_alt_outlined),
            title: const Text('영수증 촬영'),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_outlined),
            title: const Text('사진에서 선택'),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
        ],
      ),
    ),
  );
  if (source == null) return null;
  final file = await ImagePicker().pickImage(
    source: source,
    maxHeight: 2200,
    maxWidth: 2200,
    imageQuality: 86,
    requestFullMetadata: false,
  );
  return file?.readAsBytes();
}

void viewReceipt(BuildContext context, Future<Uint8List> bytes) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('영수증')),
        body: Center(
          child: FutureBuilder<Uint8List>(
            future: bytes,
            builder: (ctx, s) {
              if (s.hasError) return const Text('영수증을 열 수 없습니다.');
              if (!s.hasData) return const CircularProgressIndicator();
              return InteractiveViewer(
                maxScale: 6,
                child: Image.memory(s.requireData),
              );
            },
          ),
        ),
      ),
    ),
  );
}
