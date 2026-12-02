import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class StorageService {

  Future<String> promoCachePath(String sourcePath, int outputHeight) async {
    final support = await getApplicationSupportDirectory();
    final cacheDir = Directory(p.join(support.path, 'promo_cache'));
    await cacheDir.create(recursive: true);
    final stat = await File(sourcePath).stat();
    final safeName = p.basenameWithoutExtension(sourcePath).replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    final fileName = 'promo_${outputHeight}_${stat.size}_${stat.modified.millisecondsSinceEpoch}_$safeName.mp4';
    return p.join(cacheDir.path, fileName);
  }

  Future<void> trimPromoCache({int keepNewest = 4}) async {
    try {
      final support = await getApplicationSupportDirectory();
      final cacheDir = Directory(p.join(support.path, 'promo_cache'));
      if (!await cacheDir.exists()) return;
      final files = await cacheDir.list().where((e) => e is File).cast<File>().toList();
      files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      for (final file in files.skip(keepNewest)) {
        try { await file.delete(); } catch (_) {}
      }
    } catch (_) {}
  }
  Future<Directory> newWorkDirectory() async {
    final base = await getTemporaryDirectory();
    final dir = Directory(
      '${base.path}/ox_video_${DateTime.now().millisecondsSinceEpoch}',
    );
    await dir.create(recursive: true);
    return dir;
  }

  Future<bool> saveVideoWithPicker(
    String sourcePath, {
    String suggestedName = 'OX_Video.mp4',
  }) async {
    final uri = await FFmpegKitConfig.selectDocumentForWrite(
      suggestedName,
      'video/mp4',
    );
    if (uri == null) return false;

    final output = await FFmpegKitConfig.getSafParameterForWrite(uri);
    if (output == null) {
      throw Exception('Android did not provide a writable destination.');
    }

    final session = await FFmpegKit.executeWithArguments([
      '-y',
      '-i',
      sourcePath,
      '-map',
      '0',
      '-c',
      'copy',
      output,
    ]);
    final code = await session.getReturnCode();
    if (!ReturnCode.isSuccess(code)) {
      final details = await session.getOutput();
      throw Exception(
        'Could not save the completed video.${details == null || details.isEmpty ? '' : ' $details'}',
      );
    }
    return true;
  }

  Future<void> cleanupCompletedOutput(String outputPath) async {
    try {
      final dir = File(outputPath).parent;
      if (await dir.exists() && dir.path.contains('ox_video_')) {
        await dir.delete(recursive: true);
      }
    } catch (_) {
      // Temporary cleanup should never block the user.
    }
  }
}
