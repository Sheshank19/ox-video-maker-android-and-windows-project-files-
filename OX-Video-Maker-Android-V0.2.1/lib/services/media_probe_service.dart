import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import '../models/media_item.dart';

class MediaProbeService {
  Future<MediaItem> probe(String path, String name) async {
    final session = await FFprobeKit.getMediaInformation(path);
    final info = await session.getMediaInformation();
    if (info == null) {
      final output = await session.getOutput();
      throw Exception('Could not read media information for $name. ${output ?? ''}');
    }

    final seconds = double.tryParse(info.getDuration() ?? '') ?? 0;
    String? codec;
    String? sampleRate;
    String? channelLayout;
    String? videoCodec;
    int? videoWidth;
    int? videoHeight;
    String? videoPixelFormat;

    for (final stream in info.getStreams()) {
      final type = (stream.getType() ?? '').toLowerCase();
      if (type == 'audio' && codec == null) {
        codec = stream.getCodec();
        sampleRate = stream.getSampleRate();
        channelLayout = stream.getChannelLayout();
      } else if (type == 'video' && videoCodec == null) {
        videoCodec = stream.getCodec();
        videoWidth = stream.getWidth();
        videoHeight = stream.getHeight();
        videoPixelFormat = stream.getStringProperty('pix_fmt');
      }
    }

    return MediaItem(
      path: path,
      name: name,
      duration: Duration(milliseconds: (seconds * 1000).round()),
      codec: codec,
      sampleRate: sampleRate,
      channelLayout: channelLayout,
      videoCodec: videoCodec,
      videoWidth: videoWidth,
      videoHeight: videoHeight,
      videoPixelFormat: videoPixelFormat,
    );
  }
}
