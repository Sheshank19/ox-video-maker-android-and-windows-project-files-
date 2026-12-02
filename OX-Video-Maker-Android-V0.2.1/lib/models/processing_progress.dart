class ProcessingProgress {
  const ProcessingProgress({
    required this.stage,
    required this.percent,
    required this.elapsed,
    this.eta,
    this.detail,
  });

  final String stage;
  final double percent;
  final Duration elapsed;
  final Duration? eta;
  final String? detail;
}
