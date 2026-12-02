import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:ffmpeg_kit_flutter_new/statistics.dart';
import 'package:path/path.dart' as p;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/processing_progress.dart';
import '../models/video_job.dart';
import '../utils/duration_utils.dart';
import 'storage_service.dart';

class VideoEngine {
  VideoEngine(this.storage);
  final StorageService storage;
  final _progress = StreamController<ProcessingProgress>.broadcast();
  Stream<ProcessingProgress> get progress => _progress.stream;
  bool _cancelled = false;
  int? _sessionId;

  Future<void> cancel() async {
    _cancelled = true;
    final id = _sessionId;
    if (id != null) await FFmpegKit.cancel(id);
  }

  Future<String> create(VideoJob job) async {
    _cancelled = false;
    final started = DateTime.now();
    await WakelockPlus.enable();
    final work = await storage.newWorkDirectory();
    try {
      final story = p.join(work.path, 'story.m4a');
      final promoVideo = p.join(work.path, 'promo_video.mp4');
      final finalAudio = p.join(work.path, 'final_audio.m4a');
      final preVideo = p.join(work.path, 'pre_video.mp4');
      final postVideo = p.join(work.path, 'post_video.mp4');
      final joinedVideo = p.join(work.path, 'joined_video.mp4');
      final output = p.join(work.path, 'completed_video.mp4');

      await _combineStoryAudio(job, work, story, started);
      _checkCancel();
      await _preparePromo(job, promoVideo, started);
      _checkCancel();
      await _buildFinalAudio(job, story, finalAudio, started);
      _checkCancel();
      final segments = await _buildStoryVideo(job, work, preVideo, promoVideo, postVideo, started);
      _checkCancel();
      await _joinVideos(segments, joinedVideo, work, started);
      _checkCancel();
      await _run(
        stage: 'Finalizing MP4',
        command: '-y -i ${_q(joinedVideo)} -i ${_q(finalAudio)} -map 0:v:0 -map 1:a:0 -c:v copy -c:a copy -shortest -movflags +faststart ${_q(output)}',
        expected: job.finalDuration,
        overallStart: 90,
        overallSpan: 10,
        started: started,
      );
      _emit('Video completed', 100, started, detail: '${(File(output).lengthSync() / 1048576).toStringAsFixed(1)} MB');
      return output;
    } catch (_) {
      try {
        if (await work.exists()) await work.delete(recursive: true);
      } catch (_) {}
      rethrow;
    } finally {
      await WakelockPlus.disable();
    }
  }

  Future<void> _combineStoryAudio(VideoJob job, Directory work, String story, DateTime started) async {
    if (job.fastAudioPath) {
      final list = File(p.join(work.path, 'audio_list.txt'));
      await list.writeAsString(job.audio.map((e) => "file '${_concatEscape(e.path)}'").join('\n'));
      await _run(
        stage: 'Combining story audio',
        command: '-y -fflags +genpts -f concat -safe 0 -i ${_q(list.path)} -vn -c:a copy ${_q(story)}',
        expected: job.storyDuration,
        overallStart: 0,
        overallSpan: 8,
        started: started,
      );
      return;
    }

    final normalized = <String>[];
    for (var i = 0; i < job.audio.length; i++) {
      final item = job.audio[i];
      final out = p.join(work.path, 'audio_${i.toString().padLeft(3, '0')}.m4a');
      await _run(
        stage: 'Normalizing audio ${i + 1}/${job.audio.length}',
        command: '-y -i ${_q(item.path)} -vn -ar 48000 -ac 2 -c:a aac -b:a 160k ${_q(out)}',
        expected: item.duration,
        overallStart: (i / job.audio.length) * 8,
        overallSpan: 8 / job.audio.length,
        started: started,
      );
      normalized.add(out);
    }
    final list = File(p.join(work.path, 'audio_list.txt'));
    await list.writeAsString(normalized.map((e) => "file '${_concatEscape(e)}'").join('\n'));
    await _run(
      stage: 'Combining normalized audio',
      command: '-y -f concat -safe 0 -i ${_q(list.path)} -vn -c:a copy ${_q(story)}',
      expected: job.storyDuration,
      overallStart: 7,
      overallSpan: 1,
      started: started,
    );
  }

  Future<void> _preparePromo(VideoJob job, String promoVideo, DateTime started) async {
    final promo = job.promo;
    if (promo == null) {
      _emit('No promo selected', 55, started, detail: 'Skipping promo preparation');
      return;
    }
    final width = job.outputWidth;
    final height = job.outputHeight;
    final cachePath = await storage.promoCachePath(promo.path, height);
    final cached = File(cachePath);

    if (await cached.exists() && await cached.length() > 0) {
      await cached.copy(promoVideo);
      _emit('Preparing promo', 55, started, detail: 'Using prepared promo cache');
      return;
    }

    if (promo.canCopyVideoDirectly(width, height)) {
      await _run(
        stage: 'Preparing promo - preserving original quality',
        command: '-y -fflags +genpts -i ${_q(promo.path)} -map 0:v:0 -an -c:v copy -video_track_timescale 90000 -avoid_negative_ts make_zero -movflags +faststart ${_q(promoVideo)}',
        expected: promo.duration,
        overallStart: 8,
        overallSpan: 47,
        started: started,
      );
    } else {
      final crf = height == 1080 ? 20 : 22;
      await _run(
        stage: 'Preparing promo',
        command: '-y -i ${_q(promo.path)} -map 0:v:0 -an -vf "setpts=PTS-STARTPTS,scale=$width:$height:force_original_aspect_ratio=decrease,pad=$width:$height:(ow-iw)/2:(oh-ih)/2,setsar=1" -c:v libx264 -preset ultrafast -crf $crf -pix_fmt yuv420p -profile:v high -level 4.1 -fps_mode passthrough -video_track_timescale 90000 -movflags +faststart ${_q(promoVideo)}',
        expected: promo.duration,
        overallStart: 8,
        overallSpan: 47,
        started: started,
      );
    }

    try {
      await File(promoVideo).copy(cachePath);
      await storage.trimPromoCache();
    } catch (_) {
      // Promo caching is only a speed optimization; never fail the render because of it.
    }
  }

  Future<void> _buildFinalAudio(VideoJob job, String story, String finalAudio, DateTime started) async {
    final promo = job.promo;
    if (promo == null) {
      await File(story).copy(finalAudio);
      _emit('Building final audio', 64, started, detail: 'Story audio copied');
      return;
    }

    final insert = job.insertAt.inMilliseconds / 1000.0;
    final storySeconds = job.storyDuration.inMilliseconds / 1000.0;
    final promoSeconds = promo.duration.inMilliseconds / 1000.0;
    final parts = <String>[];
    final filters = <String>[];
    if (insert > 0.0005) {
      filters.add('[0:a]atrim=start=0:end=${insert.toStringAsFixed(6)},asetpts=PTS-STARTPTS[prea]');
      parts.add('[prea]');
    }
    filters.add('[1:a]aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo,atrim=start=0:end=${promoSeconds.toStringAsFixed(6)},asetpts=PTS-STARTPTS[promoa]');
    parts.add('[promoa]');
    if (storySeconds - insert > 0.0005) {
      filters.add('[0:a]atrim=start=${insert.toStringAsFixed(6)},asetpts=PTS-STARTPTS[posta]');
      parts.add('[posta]');
    }
    filters.add('${parts.join()}concat=n=${parts.length}:v=0:a=1[outa]');
    await _run(
      stage: 'Building final audio',
      command: '-y -i ${_q(story)} -i ${_q(promo.path)} -filter_complex "${filters.join(';')}" -map "[outa]" -c:a aac -b:a 160k -ar 48000 ${_q(finalAudio)}',
      expected: job.finalDuration,
      overallStart: 55,
      overallSpan: 9,
      started: started,
    );
  }

  Future<List<String>> _buildStoryVideo(VideoJob job, Directory work, String preVideo, String promoVideo, String postVideo, DateTime started) async {
    final segments = <String>[];
    if (job.hasPromo) {
      final insert = job.insertAt;
      final after = job.storyDuration - insert;
      if (insert > Duration.zero) {
        await _buildStillSegment(job, work, 'pre', insert, preVideo, 'Story video before promo', 64, 8, started);
        segments.add(preVideo);
      }
      segments.add(promoVideo);
      if (after > Duration.zero) {
        await _buildStillSegment(job, work, 'post', after, postVideo, 'Story video after promo', 72, 8, started);
        segments.add(postVideo);
      }
    } else {
      await _buildStillSegment(job, work, 'story', job.storyDuration, preVideo, 'Creating story video', 64, 16, started);
      segments.add(preVideo);
    }
    return segments;
  }

  Future<void> _buildStillSegment(VideoJob job, Directory work, String name, Duration segmentDuration, String output, String stage, double overallStart, double overallSpan, DateTime started) async {
    final seconds = segmentDuration.inMilliseconds / 1000.0;
    final timeline = File(p.join(work.path, '${name}_timeline.ffconcat'));
    final lines = <String>['ffconcat version 1.0'];
    final chunks = (seconds / 5.0).floor();
    final remainder = seconds - chunks * 5.0;
    for (var i = 0; i < chunks; i++) {
      lines.add("file '${_concatEscape(job.posterPath)}'");
      lines.add('duration 5');
    }
    if (remainder > 0.0005) {
      lines.add("file '${_concatEscape(job.posterPath)}'");
      lines.add('duration ${remainder.toStringAsFixed(6)}');
    }
    lines.add("file '${_concatEscape(job.posterPath)}'");
    await timeline.writeAsString('${lines.join('\n')}\n');

    final width = job.outputWidth;
    final height = job.outputHeight;
    await _run(
      stage: stage,
      command: '-y -f concat -safe 0 -i ${_q(timeline.path)} -an -vf "scale=$width:$height:force_original_aspect_ratio=decrease,pad=$width:$height:(ow-iw)/2:(oh-ih)/2,setsar=1" -c:v libx264 -preset ultrafast -tune stillimage -crf 30 -pix_fmt yuv420p -profile:v high -level 4.1 -fps_mode vfr -video_track_timescale 90000 ${_q(output)}',
      expected: segmentDuration,
      overallStart: overallStart,
      overallSpan: overallSpan,
      started: started,
    );
  }

  Future<void> _joinVideos(List<String> segments, String joinedVideo, Directory work, DateTime started) async {
    if (segments.length == 1) {
      await File(segments.first).copy(joinedVideo);
      _emit('Joining video sections', 90, started, detail: 'Single video section');
      return;
    }
    final list = File(p.join(work.path, 'video_list.txt'));
    await list.writeAsString(segments.map((e) => "file '${_concatEscape(e)}'").join('\n'));
    await _run(
      stage: 'Joining video sections',
      command: '-y -f concat -safe 0 -i ${_q(list.path)} -map 0:v:0 -c:v copy -an -movflags +faststart ${_q(joinedVideo)}',
      expected: const Duration(seconds: 1),
      overallStart: 80,
      overallSpan: 10,
      started: started,
    );
  }

  Future<void> _run({
    required String stage,
    required String command,
    required Duration expected,
    required double overallStart,
    required double overallSpan,
    required DateTime started,
  }) async {
    _checkCancel();
    final completer = Completer<void>();
    final session = await FFmpegKit.executeAsync(
      command,
      (completedSession) async {
        final code = await completedSession.getReturnCode();
        if (ReturnCode.isSuccess(code)) {
          if (!completer.isCompleted) completer.complete();
        } else if (ReturnCode.isCancel(code) || _cancelled) {
          if (!completer.isCompleted) completer.completeError(const VideoEngineCancelled());
        } else {
          final output = await completedSession.getOutput();
          if (!completer.isCompleted) completer.completeError(Exception('$stage failed. ${output ?? ''}'));
        }
      },
      null,
      (Statistics stats) {
        final expectedMs = expected.inMilliseconds <= 0 ? 1 : expected.inMilliseconds;
        final local = (stats.getTime() / expectedMs).clamp(0.0, 1.0);
        _emit(stage, overallStart + (local * overallSpan), started, detail: stats.getSpeed()?.toString());
      },
    );
    _sessionId = session.getSessionId();
    await completer.future;
    _sessionId = null;
    _emit(stage, overallStart + overallSpan, started);
  }

  void _emit(String stage, double percent, DateTime started, {String? detail}) {
    final elapsed = DateTime.now().difference(started);
    Duration? eta;
    if (percent > 1 && percent < 100) {
      eta = Duration(milliseconds: (elapsed.inMilliseconds * (100 - percent) / percent).round());
    }
    _progress.add(ProcessingProgress(stage: stage, percent: percent.clamp(0, 100).toDouble(), elapsed: elapsed, eta: eta, detail: detail));
  }

  void _checkCancel() {
    if (_cancelled) throw const VideoEngineCancelled();
  }

  String _q(String value) => "'${value.replaceAll("'", "'\\''")}'";
  String _concatEscape(String value) => value.replaceAll("'", "'\\''");
}

class VideoEngineCancelled implements Exception {
  const VideoEngineCancelled();
  @override
  String toString() => 'Video creation cancelled';
}
