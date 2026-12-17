import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Persists custom background images and videos inside the app's private
/// documents directory (`<appDocs>/backgrounds/`) and automatically cleans up
/// stale files whenever the background is replaced or reset.
class BackgroundStorageService {
  BackgroundStorageService._();

  static final BackgroundStorageService instance = BackgroundStorageService._();

  static const String _folderName = 'backgrounds';

  Future<Directory> _ensureDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, _folderName));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Copies a picked file from [sourcePath] (or writes [bytes] if no direct
  /// path is available) into `<appDocs>/backgrounds/` and deletes older files.
  /// Returns the persisted file's basename (stored in SQLite `settings`).
  Future<String> saveBackground({
    String? sourcePath,
    Uint8List? bytes,
    required String originalFileName,
  }) async {
    final dir = await _ensureDir();
    final rawExt = p.extension(originalFileName).toLowerCase();
    final safeExt = RegExp(r'^\.[a-z0-9]{1,6}$').hasMatch(rawExt)
        ? rawExt
        : '.bin';
    final fileName = 'bg_${DateTime.now().millisecondsSinceEpoch}$safeExt';
    final targetPath = p.join(dir.path, fileName);
    final targetFile = File(targetPath);

    if (sourcePath != null && sourcePath.isNotEmpty) {
      final src = File(sourcePath);
      if (await src.exists()) {
        await src.copy(targetPath);
      } else if (bytes != null && bytes.isNotEmpty) {
        await targetFile.writeAsBytes(bytes, flush: true);
      } else {
        throw const FileSystemException('无法读取所选媒体文件');
      }
    } else if (bytes != null && bytes.isNotEmpty) {
      await targetFile.writeAsBytes(bytes, flush: true);
    } else {
      throw const FileSystemException('所选媒体文件内容为空');
    }

    await cleanupExcept(fileName);
    return fileName;
  }

  /// Resolves a stored basename to an existing local [File], or `null` if
  /// missing (for example, after restoring a JSON backup on another device).
  Future<File?> resolveFile(String? fileName) async {
    if (fileName == null || fileName.isEmpty) return null;
    // Guard against path traversal if an edited backup contains separators.
    final safeName = p.basename(fileName);
    if (safeName != fileName) return null;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final file = File(p.join(docs.path, _folderName, safeName));
      if (await file.exists()) {
        return file;
      }
    } catch (error) {
      debugPrint('BackgroundStorageService.resolveFile failed: $error');
    }
    return null;
  }

  /// Removes all cached background files except [keepFileName] (if provided).
  Future<void> cleanupExcept(String? keepFileName) async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docs.path, _folderName));
      if (!await dir.exists()) return;
      await for (final entity in dir.list()) {
        if (entity is File && p.basename(entity.path) != keepFileName) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (error) {
      debugPrint('BackgroundStorageService.cleanupExcept failed: $error');
    }
  }

  Future<void> clearAll() => cleanupExcept(null);
}
