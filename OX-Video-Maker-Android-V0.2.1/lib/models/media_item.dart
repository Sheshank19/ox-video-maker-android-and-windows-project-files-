class MediaItem {
  const MediaItem({
    required this.path,
    required this.name,
    required this.duration,
    this.codec,
    this.sampleRate,
    this.channelLayout,
    this.videoCodec,
    this.videoWidth,
    this.videoHeight,
    this.videoPixelFormat,
  });

  final String path;
  final String name;
  final Duration duration;
  final String? codec;
  final String? sampleRate;
  final String? channelLayout;
  final String? videoCodec;
  final int? videoWidth;
  final int? videoHeight;
  final String? videoPixelFormat;

  bool get isFastAacCompatible {
    final layout = (channelLayout ?? '').toLowerCase();
    return (codec ?? '').toLowerCase() == 'aac' &&
        sampleRate == '48000' &&
        (layout == 'stereo' || layout == '2 channels' || layout.isEmpty);
  }

  bool canCopyVideoDirectly(int width, int height) {
    final pixel = (videoPixelFormat ?? '').toLowerCase();
    return (videoCodec ?? '').toLowerCase() == 'h264' &&
        videoWidth == width &&
        videoHeight == height &&
        (pixel.isEmpty || pixel == 'yuv420p' || pixel == 'yuvj420p');
  }
}
