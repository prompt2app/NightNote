import 'dart:math';

String _two(int n) => n.toString().padLeft(2, '0');

/// 只有日期、没有时区的日子，存成 2026-12-27。
String dayKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';
DateTime parseDay(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

String newId() {
  final r = Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

enum LedgerType {
  spend('花销'),
  given('我随礼'),
  received('收礼');

  const LedgerType(this.label);
  final String label;
  bool get isGift => this != spend;
}

const spendCategories = ['吃饭', '买菜', '购物', '交通', '住房', '医疗', '孩子', '娱乐', '其他'];
const giftCategories = ['结婚', '满月', '生日', '乔迁', '升学', '白事', '过节', '看望', '其他'];

sealed class Record {
  Record({required this.id, required this.date, required this.createdAt, required this.updatedAt});

  final String id;
  final DateTime date;
  final int createdAt;
  final int updatedAt;

  Map<String, dynamic> toJson();

  static final _idPattern = RegExp(r'^[0-9a-f]{32}$');
  static bool validId(String s) => _idPattern.hasMatch(s);

  /// 备份文件是外来数据：编号会用作文件名，所以格式不对就拒绝。
  static Record fromJson(Map<String, dynamic> j) {
    final id = j['id'] as String;
    if (!validId(id)) throw const FormatException('bad id');
    final date = parseDay(j['date'] as String);
    final created = j['createdAt'] as int, updated = j['updatedAt'] as int;
    switch (j['kind']) {
      case 'diary':
        final photos = List<String>.from(j['photos'] as List? ?? const []);
        if (!photos.every(validId)) throw const FormatException('bad photo id');
        return Diary(
            id: id, date: date, createdAt: created, updatedAt: updated,
            title: j['title'] as String, body: j['body'] as String, photos: photos,
            photoAt: switch (j['photoAt']) { final List l when l.every((x) => x is int) => l.cast<int>().toList(), _ => null });
      case 'ledger':
        return Ledger(
            id: id, date: date, createdAt: created, updatedAt: updated,
            type: LedgerType.values.byName(j['type'] as String),
            cents: j['cents'] as int,
            category: j['category'] as String,
            person: j['person'] as String,
            note: j['note'] as String);
      default:
        throw const FormatException('unknown kind');
    }
  }
}

class Diary extends Record {
  Diary({required super.id, required super.date, required super.createdAt, required super.updatedAt,
    required this.title, required this.body, this.photos = const [], this.photoAt});

  static const maxPhotos = 9;

  final String title;
  final String body;

  /// 图片编号，图片本身单独加密存放，见 store.dart。
  final List<String> photos;

  /// 每张图在正文里的位置，见 diary_body.dart。
  final List<int>? photoAt;

  bool get isEmpty => title.trim().isEmpty && body.trim().isEmpty && photos.isEmpty;

  /// 没写标题时用正文第一行，只有图片时写张数。
  String get heading {
    if (title.trim().isNotEmpty) return title.trim();
    if (body.trim().isEmpty && photos.isNotEmpty) return '${photos.length} 张图片';
    return body.trim().split('\n').first;
  }

  String get excerpt {
    final lines = body.trim().split('\n').where((l) => l.trim().isNotEmpty);
    return (title.trim().isNotEmpty ? lines : lines.skip(1)).join(' ');
  }

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'diary', 'id': id, 'date': dayKey(date), 'createdAt': createdAt, 'updatedAt': updatedAt,
        'title': title, 'body': body, if (photos.isNotEmpty) ...{'photos': photos, 'photoAt': ?photoAt},
      };
}

class Ledger extends Record {
  Ledger({required super.id, required super.date, required super.createdAt, required super.updatedAt,
    required this.type, required this.cents, required this.category, this.person = '', this.note = ''});

  final LedgerType type;
  final int cents;
  final String category;
  final String person;
  final String note;

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'ledger', 'id': id, 'date': dayKey(date), 'createdAt': createdAt, 'updatedAt': updatedAt,
        'type': type.name, 'cents': cents, 'category': category, 'person': person, 'note': note,
      };
}

/// 金额一律按「分」存整数，避免小数误差。
String money(int cents) {
  final neg = cents < 0;
  final a = cents.abs();
  final yuan = (a ~/ 100).toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  final f = a % 100;
  return '${neg ? '-' : ''}¥$yuan${f == 0 ? '' : '.${_two(f)}'}';
}

int? parseCents(String s) {
  final m = RegExp(r'^(\d{0,8})(?:\.(\d{0,2}))?$').firstMatch(s.trim());
  if (m == null) return null;
  final v = (int.tryParse(m[1]!) ?? 0) * 100 + int.parse((m[2] ?? '').padRight(2, '0'));
  return v > 0 ? v : null;
}

class PersonSummary {
  PersonSummary(this.name);
  final String name;
  int received = 0;
  int given = 0;
  final List<Ledger> items = [];
}
