import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

/// 选图、拍照。系统会把未加密的原图放进缓存目录，用完必须删掉。
class PhotoPicker {
  static const _channel = MethodChannel('nightnote/photo');
  static const _side = 1920, _quality = 85;

  static Future<List<XFile>> pick({required bool camera, required int limit}) async {
    // 安卓上缩小由 shrink 来做：image_picker 缩出来有锯齿，还会保留拍摄位置。
    final side = Platform.isAndroid ? null : _side.toDouble();
    final quality = Platform.isAndroid ? null : _quality;
    final p = ImagePicker();
    if (camera || limit == 1) {
      final f = await p.pickImage(
          source: camera ? ImageSource.camera : ImageSource.gallery,
          maxWidth: side, maxHeight: side, imageQuality: quality, requestFullMetadata: false);
      return [?f];
    }
    return p.pickMultiImage(
        maxWidth: side, maxHeight: side, imageQuality: quality, limit: limit, requestFullMetadata: false);
  }

  /// 长边缩到 1920，转成 JPEG，去掉拍摄位置等信息。
  static Future<Uint8List> shrink(XFile f) async => Platform.isAndroid
      ? (await _channel.invokeMethod<Uint8List>('shrink', {'path': f.path, 'side': _side, 'quality': _quality}))!
      : await f.readAsBytes();

  static Future<void> discard(XFile f) async {
    try {
      final file = File(f.path);
      if (await file.exists()) await file.delete();
      if (_uuid.hasMatch(file.parent.uri.pathSegments.lastWhere((s) => s.isNotEmpty))) {
        await file.parent.delete(recursive: true);
      }
    } catch (_) {}
  }

  static final _uuid = RegExp(r'^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}');

  /// 启动和导入后清一遍：选图中途被系统关掉时留下的原图，以及导入导出用过的备份文件。
  static Future<void> cleanUp(Directory cache) async {
    try {
      await for (final f in cache.list()) {
        final name = f.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        if (_uuid.hasMatch(name) || name == 'file_picker' || name.endsWith('.diary')) {
          try {
            await f.delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
}
