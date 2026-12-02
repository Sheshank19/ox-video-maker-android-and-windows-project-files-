final _token = RegExp(r'(\d+)|(\D+)');

int naturalCompare(String a, String b) {
  final aa = _token.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
  final bb = _token.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
  final count = aa.length < bb.length ? aa.length : bb.length;
  for (var i = 0; i < count; i++) {
    final ai = int.tryParse(aa[i]);
    final bi = int.tryParse(bb[i]);
    int result;
    if (ai != null && bi != null) {
      result = ai.compareTo(bi);
    } else {
      result = aa[i].compareTo(bb[i]);
    }
    if (result != 0) return result;
  }
  return aa.length.compareTo(bb.length);
}
