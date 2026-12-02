import 'insertion_mode.dart';
import 'media_item.dart';

class VideoJob {
  const VideoJob({
    required this.promo,
    required this.posterPath,
    required this.audio,
    required this.mode,
    required this.afterEpisodeIndex,
    required this.customInsert,
    required this.outputHeight,
    required this.outputName,
  });

  final MediaItem? promo;
  final String posterPath;
  final List<MediaItem> audio;
  final InsertionMode mode;
  final int afterEpisodeIndex;
  final Duration customInsert;
  final int outputHeight;
  final String outputName;

  bool get hasPromo => promo != null;
  String get outputFileName {
    var value = outputName.trim();
    if (value.toLowerCase().endsWith('.mp4')) value = value.substring(0, value.length - 4);
    value = value.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    if (value.isEmpty) value = 'OX_Video';
    return '$value.mp4';
  }
  int get outputWidth => outputHeight == 1080 ? 1920 : 1280;
  String get qualityLabel => outputHeight == 1080 ? '1080p High Quality' : '720p Efficient';

  Duration get storyDuration => audio.fold<Duration>(
        Duration.zero,
        (sum, item) => sum + item.duration,
      );

  Duration get finalDuration => storyDuration + (promo?.duration ?? Duration.zero);

  Duration get insertAt {
    if (!hasPromo) return Duration.zero;
    switch (mode) {
      case InsertionMode.afterFirstEpisode:
        return audio.first.duration;
      case InsertionMode.afterEpisode:
        return audio.take(afterEpisodeIndex + 1).fold<Duration>(
              Duration.zero,
              (sum, item) => sum + item.duration,
            );
      case InsertionMode.customTime:
        return customInsert;
    }
  }

  bool get fastAudioPath =>
      audio.isNotEmpty && audio.every((item) => item.isFastAacCompatible);
}
