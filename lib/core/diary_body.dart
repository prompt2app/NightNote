/// 正文里文字和图片的排列：文字、图片、文字、图片……文字。
/// 文字段总比图片多一段，段可以为空。
class DiaryBody {
  DiaryBody(this.texts, this.photos) : assert(texts.length == photos.length + 1);

  final List<String> texts;
  final List<String> photos;

  /// 存储时正文是纯文字，另记每张图在正文里的位置 [at]。没有位置的（1.2.0 及以前）都放末尾。
  factory DiaryBody.parse(String body, List<String> photos, List<int>? at) {
    var ok = at != null && at.length == photos.length;
    for (var i = 0; ok && i < photos.length; i++) {
      ok = at![i] >= (i == 0 ? 0 : at[i - 1]) && at[i] <= body.length;
    }
    final pos = ok ? at! : List.filled(photos.length, body.length);
    final texts = <String>[];
    for (var i = 0; i <= photos.length; i++) {
      var t = body.substring(i == 0 ? 0 : pos[i - 1], i == photos.length ? body.length : pos[i]);
      if (i > 0 && t.startsWith('\n')) t = t.substring(1); // 图片后面补的换行
      texts.add(t);
    }
    return DiaryBody(texts, [...photos]);
  }

  (String, List<int>) compose() {
    final b = StringBuffer(texts.first);
    final at = <int>[];
    for (var i = 0; i < photos.length; i++) {
      at.add(b.length);
      if (texts[i + 1].isNotEmpty) b.write('\n${texts[i + 1]}');
    }
    return (b.toString(), at);
  }

  /// 在第 [block] 段文字的 [offset] 处插入图片。
  void insert(int block, int offset, List<String> ids) {
    if (ids.isEmpty) return;
    final t = texts[block], o = offset.clamp(0, t.length);
    var before = t.substring(0, o), after = t.substring(o);
    if (before.endsWith('\n')) before = before.substring(0, before.length - 1);
    if (after.startsWith('\n')) after = after.substring(1);
    texts.replaceRange(block, block + 1, [before, for (var i = 1; i < ids.length; i++) '', after]);
    photos.insertAll(block, ids);
  }

  void remove(int i) {
    photos.removeAt(i);
    texts.replaceRange(i, i + 2, [_join(texts[i], texts[i + 1])]);
  }

  bool canUp(int i) => i > 0 || texts[i].trim().isNotEmpty;
  bool canDown(int i) => i < photos.length - 1 || texts[i + 1].trim().isNotEmpty;

  /// 上移一段文字；紧挨着图片时和上一张换位置。
  void up(int i) {
    if (!canUp(i)) return;
    if (texts[i].trim().isEmpty) return _swap(i - 1);
    final lines = texts[i].split('\n');
    var n = lines.length - 1;
    while (lines[n].trim().isEmpty) {
      n--;
    }
    texts[i + 1] = _join(lines.sublist(n).join('\n'), texts[i + 1]);
    texts[i] = lines.sublist(0, n).join('\n');
  }

  void down(int i) {
    if (!canDown(i)) return;
    if (texts[i + 1].trim().isEmpty) return _swap(i);
    final lines = texts[i + 1].split('\n');
    var n = 0;
    while (lines[n].trim().isEmpty) {
      n++;
    }
    texts[i] = _join(texts[i], lines.sublist(0, n + 1).join('\n'));
    texts[i + 1] = lines.sublist(n + 1).join('\n');
  }

  void _swap(int i) {
    final p = photos[i];
    photos[i] = photos[i + 1];
    photos[i + 1] = p;
  }

  static String _join(String a, String b) => a.isEmpty ? b : b.isEmpty ? a : '$a\n$b';
}
