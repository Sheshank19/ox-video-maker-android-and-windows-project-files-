Duration? parseUserDuration(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final parts = text.split(':');
  if (parts.length < 2 || parts.length > 3) return null;
  final values = parts.map(int.tryParse).toList();
  if (values.any((v) => v == null)) return null;
  int h = 0, m = 0, s = 0;
  if (parts.length == 2) {
    m = values[0]!;
    s = values[1]!;
  } else {
    h = values[0]!;
    m = values[1]!;
    s = values[2]!;
  }
  if (m < 0 || s < 0 || m > 59 || s > 59 || h < 0) return null;
  return Duration(hours: h, minutes: m, seconds: s);
}

String formatDuration(Duration value) {
  final total = value.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  if (h > 0) return '${h}h ${m.toString().padLeft(2, '0')}m ${s.toString().padLeft(2, '0')}s';
  return '${m}m ${s.toString().padLeft(2, '0')}s';
}

String ffTime(Duration value) => (value.inMilliseconds / 1000).toStringAsFixed(3);
