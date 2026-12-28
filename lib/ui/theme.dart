import 'dart:math';

import 'package:material_ui/material_ui.dart';

const serif = 'DiarySerif';
const ink = Color(0xFF1E2540);
const muted = Color(0xFF6B728A);
const body2 = Color(0xFF5A617A);
const hairline = Color(0xFFE8EAF1);
const danger = Color(0xFFB93040);

enum Scene { hills, blossom, sea, forest, snow }

class Scheme {
  const Scheme(this.id, this.name, this.scene, this.sky, this.far, this.near, this.accent, this.deep, this.wash);
  final String id, name;
  final Scene scene;
  final List<Color> sky;
  final Color far, near;
  final Color accent, deep, wash;

  static Scheme of(String id) => schemes.firstWhere((s) => s.id == id, orElse: () => schemes.first);
}

const schemes = [
  Scheme('night', '夜山', Scene.hills, [Color(0xFF0B1338), Color(0xFF26397F), Color(0xFF8FA3E6)],
      Color(0xFF6A80D0), Color(0xFF0B1334), Color(0xFF2F4BC7), Color(0xFF17255F), Color(0xFFAAB8EE)),
  Scheme('sakura', '樱花', Scene.blossom, [Color(0xFFC4487C), Color(0xFFDB6F98), Color(0xFFF2A2B9)],
      Color(0xFFE88FAE), Color(0xFFB23D70), Color(0xFFC73A75), Color(0xFFC8447B), Color(0xFFF5BFD3)),
  Scheme('dusk', '晚霞', Scene.sea, [Color(0xFF2A1A4E), Color(0xFF8C4377), Color(0xFFF6B08F)],
      Color(0xFFC8728A), Color(0xFF2B1640), Color(0xFFA23E6C), Color(0xFF4A2258), Color(0xFFE3B3C8)),
  Scheme('mist', '晨雾', Scene.forest, [Color(0xFF17424D), Color(0xFF3B777C), Color(0xFF8DBDB6)],
      Color(0xFF6FA5A0), Color(0xFF0E3037), Color(0xFF23737A), Color(0xFF17474F), Color(0xFFA5CFCD)),
  Scheme('snow', '初雪', Scene.snow, [Color(0xFF35435F), Color(0xFF5E7293), Color(0xFF9DB0CB)],
      Color(0xFF7587A6), Color(0xFFEAF0F8), Color(0xFF4A6491), Color(0xFF33486F), Color(0xFFB4C4DE)),
];

ThemeData themeFor(Scheme s) => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: s.accent, primary: s.accent, surface: Colors.white, error: danger),
      scaffoldBackgroundColor: Colors.white,
      textTheme: const TextTheme().apply(bodyColor: ink, displayColor: ink),
      textSelectionTheme: TextSelectionThemeData(
          cursorColor: s.accent, selectionColor: s.wash.withValues(alpha: .5), selectionHandleColor: s.accent),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: ink),
    );

/// 主题画面：每套主题画的东西不一样，不只是换颜色。
class Scenery extends StatelessWidget {
  const Scenery(this.scheme, {super.key, required this.ridge, required this.moon, this.moonSize = 14});
  final Scheme scheme;
  final double ridge; // 地面景物的高度
  final Alignment moon;
  final double moonSize;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
      child: CustomPaint(painter: _SceneryPainter(scheme, ridge, moon, moonSize), size: Size.infinite));
}

class _SceneryPainter extends CustomPainter {
  _SceneryPainter(this.s, this.ridge, this.moon, this.moonSize);
  final Scheme s;
  final double ridge, moonSize;
  final Alignment moon;

  static double _rnd(num i, num q) {
    final v = sin(i * 127.1 + q * 311.7) * 43758.5453;
    return v - v.floorToDouble();
  }

  static double _noise(double x, num q) {
    final i = x.floorToDouble(), f = x - i, u = f * f * (3 - 2 * f);
    return _rnd(i, q) * (1 - u) + _rnd(i + 1, q) * u;
  }

  static Paint _fill(Color c, [double alpha = 1]) => Paint()..color = c.withValues(alpha: alpha);

  static Paint _down(Rect r, List<Color> colors, [List<double>? stops]) => Paint()
    ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors, stops: stops)
        .createShader(r);

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.clipRect(all);
    // 锁屏底部有白色的字，天色压暗一些
    final low = size.height > 500 ? Color.lerp(s.sky[2], s.sky[1], .5)! : s.sky[2];
    canvas.drawRect(all, _down(all, [s.sky[0], s.sky[1], low], [0, .5, max(.55, 1 - ridge / size.height * .45)]));
    switch (s.scene) {
      case Scene.hills:
        _stars(canvas, size);
        _disc(canvas, moon.alongSize(size), moonSize);
        _hills(canvas, size);
      case Scene.blossom:
        _blossom(canvas, size);
      case Scene.sea:
        _sea(canvas, size);
      case Scene.forest:
        _disc(canvas, moon.alongSize(size), moonSize * 1.15);
        _forest(canvas, size);
      case Scene.snow:
        _snow(canvas, size);
    }
  }

  void _disc(Canvas canvas, Offset c, double r, [Color color = const Color(0xFFFDFDFF), double spread = 4.6]) {
    final glow = Rect.fromCircle(center: c, radius: r * spread);
    canvas.drawCircle(
        c, r * spread,
        Paint()
          ..shader = RadialGradient(colors: [color.withValues(alpha: .42), color.withValues(alpha: 0)], stops: [.83 / spread, 1])
              .createShader(glow));
    canvas.drawCircle(c, r, _fill(color));
  }

  void _stars(Canvas canvas, Size z) {
    for (var k = 0; k < 26; k++) {
      canvas.drawCircle(Offset(_rnd(k, 3) * z.width, _rnd(k, 8) * (z.height - ridge) * .62), .5 + _rnd(k, 5) * .7,
          _fill(Colors.white, .25 + _rnd(k, 6) * .5));
    }
  }

  /// 从 y(x) 往下填满。
  void _ground(Canvas canvas, Size z, double Function(double x) y, List<Color> colors) {
    final path = Path()..moveTo(0, z.height);
    for (var x = 0.0; x <= z.width + 2; x += 2) {
      path.lineTo(x, y(x));
    }
    path
      ..lineTo(z.width + 2, z.height)
      ..close();
    canvas.drawPath(path, _down(path.getBounds(), colors));
  }

  void _hills(Canvas canvas, Size z) {
    const freq = [.011, .013, .0125, .015, .012];
    final haze = Color.lerp(s.far, Colors.white, .15)!;
    for (var k = 0; k < 5; k++) {
      final top = Color.lerp(s.far, s.near, k / 4)!;
      _ground(canvas, z, (x) {
        final n = _noise(x * freq[k] + k * 7, k + 2) * .72 +
            _noise(x * freq[k] * 2.7, k + 11) * .2 +
            _noise(x * freq[k] * 8, k + 21) * .06;
        return z.height - ridge * (.62 - k * .13) - ridge * .5 * (n - .2);
      }, [top, k == 4 ? top : Color.lerp(top, haze, .55)!]);
    }
  }

  /// 整屏的锁屏上，中间是文字和数字键，花瓣和雪花不飘到那里。
  static bool _overKeys(Offset p, Size z) =>
      z.height > 500 && p.dx > z.width * .1 && p.dx < z.width * .9 && p.dy > z.height * .24 && p.dy < z.height * .82;

  // ---- 樱花 ----

  void _flower(Canvas canvas, Offset c, double r, double turn, double tint) {
    final petal = Color.lerp(const Color(0xFFFFF6F8), const Color(0xFFFFCBDA), tint)!;
    for (var i = 0; i < 5; i++) {
      canvas
        ..save()
        ..translate(c.dx, c.dy)
        ..rotate(turn + i * 2 * pi / 5)
        ..drawOval(Rect.fromCenter(center: Offset(0, -r * .56), width: r * .82, height: r * .98), _fill(petal));
      canvas.restore();
    }
    canvas.drawCircle(c, r * .2, _fill(const Color(0xFFD9437D)));
  }

  void _blossom(Canvas canvas, Size z) {
    final m = moon.alongSize(z);
    _disc(canvas, m, moonSize * 1.5, const Color(0xFFFFF4EE));
    for (var k = 0; k < 4; k++) {
      final top = Color.lerp(s.far, s.near, k / 3)!;
      _ground(
          canvas, z,
          (x) =>
              z.height -
              ridge * (.5 - k * .11) -
              ridge * .1 * sin(x * (.012 + k * .003) + k * 2.2) -
              ridge * .04 * sin(x * .03 + k),
          [top, Color.lerp(top, s.sky.last, k == 3 ? .1 : .45)!]);
    }
    // 花枝从右边伸进来，避开标题和按钮。
    final u = moonSize / 13, start = Offset(z.width + 6, m.dy + 46 * u);
    Offset at(double x, double y) => start + Offset(-x * u, y * u);
    final wood = Paint()
      ..color = const Color(0xFF7A2C50)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    void twig(Offset a, Offset c, Offset b, double w) => canvas.drawPath(
        Path()
          ..moveTo(a.dx, a.dy)
          ..quadraticBezierTo(c.dx, c.dy, b.dx, b.dy),
        wood..strokeWidth = w * u);
    twig(at(0, 0), at(48, -14), at(104, 6), 3.2);
    twig(at(40, -7), at(60, -30), at(80, -30), 2);
    twig(at(62, -5), at(76, 14), at(84, 26), 1.8);
    const spots = [
      [18.0, -8.0, 10.0], [36.0, 4.0, 8.0], [46.0, -14.0, 11.0], [66.0, -27.0, 9.0], [82.0, -31.0, 7.0],
      [68.0, 2.0, 10.0], [86.0, 27.0, 8.0], [90.0, -1.0, 9.0], [106.0, 7.0, 7.0], [28.0, -22.0, 7.0],
    ];
    for (var i = 0; i < spots.length; i++) {
      final p = spots[i];
      _flower(canvas, at(p[0], p[1]), p[2] * u, _rnd(i, 4) * 6, _rnd(i, 9));
    }
    // 飘落的花瓣
    for (var k = 0; k < 24; k++) {
      final r = (2 + _rnd(k, 5) * 2.4) * u, p = Offset(_rnd(k, 13) * z.width, _rnd(k, 18) * z.height);
      if (_overKeys(p, z)) continue;
      canvas
        ..save()
        ..translate(p.dx, p.dy)
        ..rotate(_rnd(k, 7) * 6)
        ..drawOval(Rect.fromCenter(center: Offset.zero, width: r * 2, height: r * 1.15),
            _fill(const Color(0xFFFFE9EF), .45 + _rnd(k, 6) * .45));
      canvas.restore();
    }
  }

  // ---- 海上落日 ----

  void _sea(Canvas canvas, Size z) {
    final full = z.height > 500; // 锁屏：海面放到数字键下面
    final u = moonSize / 13, line = z.height - ridge * (full ? .33 : .62), sun = Offset(moon.alongSize(z).dx, line);
    for (var k = 0; k < 6; k++) {
      final w = z.width * (.16 + _rnd(k, 4) * .26), y = full ? z.height * (.06 + k * .025) : line - ridge * (.22 + k * .15);
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(_rnd(k, 9) * z.width - w * .3, y, w, (2.5 + _rnd(k, 2) * 2.5) * u), const Radius.circular(9)),
          _fill(s.sky.last, .3));
    }
    _disc(canvas, sun, 34 * u, const Color(0xFFFFE9C4), full ? 2.2 : 4.6);
    final water = Rect.fromLTRB(0, line, z.width, z.height);
    canvas.drawRect(water, _down(water, [Color.lerp(s.far, s.sky.last, .2)!, Color.lerp(s.far, s.near, .6)!, s.near], const [0, .45, 1]));
    // 远处的海岬
    final cape = Path()
      ..moveTo(0, line + 1)
      ..lineTo(0, line - ridge * .16)
      ..quadraticBezierTo(z.width * .12, line - ridge * .2, z.width * .2, line - ridge * .08)
      ..quadraticBezierTo(z.width * .28, line - ridge * .05, z.width * .38, line + 1)
      ..close();
    canvas.drawPath(cape, _fill(Color.lerp(s.far, s.near, .62)!));
    // 倒影：一行行，像写下的字
    for (var k = 0; k < 7; k++) {
      final w = (66 - k * 7) * u, y = line + (7 + k * 11.0) * u;
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(sun.dx + (_rnd(k, 5) - .5) * 10 * u, y), width: w, height: 3.6 * u), const Radius.circular(4)),
          _fill(const Color(0xFFFFE3BE), .85 - k * .1));
    }
    for (var k = 0; k < 14; k++) {
      final y = line + _rnd(k, 3) * (z.height - line);
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(_rnd(k, 8) * z.width, y, (12 + _rnd(k, 6) * 26) * u, 1.4 * u), const Radius.circular(2)),
          _fill(Colors.white, .13));
    }
  }

  // ---- 雾里的松林 ----

  void _pine(Canvas canvas, Offset foot, double h, Paint p) {
    final path = Path();
    for (var t = 0; t < 4; t++) {
      final top = foot.dy - h * (1 - t * .2), bottom = top + h * .4, half = h * (.1 + t * .055);
      path
        ..moveTo(foot.dx, top)
        ..lineTo(foot.dx + half, bottom)
        ..lineTo(foot.dx - half, bottom)
        ..close();
    }
    canvas.drawPath(path, p);
  }

  void _forest(Canvas canvas, Size z) {
    for (var k = 0; k < 4; k++) {
      final color = Color.lerp(s.far, s.near, k / 3)!;
      double y(double x) => z.height - ridge * (.5 - k * .15) - ridge * .14 * (_noise(x * .012 + k * 5, k + 3) - .5);
      final h = ridge * (.2 + k * .055), gap = h * .42;
      for (var i = 0; i * gap < z.width + gap; i++) {
        final x = i * gap + (_rnd(i, k + 2) - .5) * gap;
        _pine(canvas, Offset(x, y(x) + h * .12), h * (.65 + _rnd(i, k + 7) * .6), _fill(color));
      }
      _ground(canvas, z, y, [color, k == 3 ? color : Color.lerp(color, s.sky.last, .75)!]);
    }
  }

  // ---- 雪坡 ----

  void _snow(Canvas canvas, Size z) {
    _disc(canvas, moon.alongSize(z), moonSize * .9);
    final mid = Color.lerp(s.far, Colors.white, .12)!;
    double far(double x) => z.height - ridge * .5 - ridge * .13 * sin(x * .011 + 1);
    double near(double x) => z.height - ridge * .34 - ridge * .08 * sin(x * .014 + 3.4);
    double front(double x) => z.height - ridge * .2 - ridge * .05 * sin(x * .012 + .4);
    void trees(double Function(double) y, double h, Color c, int seed, double density) {
      for (var i = 0; i * h * .5 < z.width; i++) {
        if (_rnd(i, seed) > density) continue;
        final x = i * h * .5, size = h * (.7 + _rnd(i, seed + 1) * .5);
        _pine(canvas, Offset(x, y(x) + 3), size, _fill(c));
      }
    }

    _ground(canvas, z, far, [s.far, mid]);
    trees(far, ridge * .16, const Color(0xFF546788), 5, .4);
    _ground(canvas, z, near, [mid, Color.lerp(mid, s.near, .3)!]);
    trees(near, ridge * .22, const Color(0xFF3B4C6C), 8, .3);
    _ground(canvas, z, front, [s.near, Colors.white]);
    final u = moonSize / 13;
    for (var k = 0; k < 60; k++) {
      final p = Offset(_rnd(k, 13) * z.width, _rnd(k, 18) * z.height);
      if (_overKeys(p, z)) continue;
      canvas.drawCircle(p, (.8 + _rnd(k, 5) * 1.7) * u,
          _fill(Colors.white, .35 + _rnd(k, 6) * .5));
    }
  }

  @override
  bool shouldRepaint(_SceneryPainter o) => o.s != s || o.ridge != ridge || o.moon != moon;
}
