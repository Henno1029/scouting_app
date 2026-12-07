import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'campsite_clock.dart';

part 'campsite_extras.dart';

/// Draws the campsite for one moment: [hour] picks the scene and the light,
/// and [time] (seconds, always counting up) moves the flames, smoke and
/// stars.
class CampsitePainter extends CustomPainter {
  CampsitePainter({
    required this.hourOf,
    required this.timeOf,
    this.seasonOf,
    this.occasionOf,
    super.repaint,
  });

  final double Function() hourOf;
  final double Function() timeOf;

  /// The patrol leading the patrol competition, whose flag flies on a
  /// patrol staff by the flagpole. Null: no flag.
  static String? leadingPatrol;

  /// The time of year; today's date if not given.
  final CampSeason Function()? seasonOf;

  /// What's on the troop calendar today; a normal day if not given.
  final CampOccasion Function()? occasionOf;

  /// Where the campout tents and the trees are on a campout day, for
  /// checking they don't overlap: x positions, and the tent and tree
  /// half-widths.
  @visibleForTesting
  static ({List<double> tents, List<double> trees, double halfWidth})
  campoutLayout(Size size) {
    final scene = _Scene(size, 12, 0, CampSeason.summer, CampOccasion.campout);
    return (
      tents: [for (final tent in scene.campoutTents) tent.at.dx],
      trees: [
        for (final tree in scene.leafyTrees) tree.dx,
        // The big pines at the edges, on wide screens.
        if (!scene.narrow)
          for (final x in const [0.015, 0.045, 0.97, 0.995]) size.width * x,
      ],
      // A small dome tent is 66 * k either side; a tree crown about 24 * k.
      halfWidth: 66 * scene.k * 0.5 + 24 * scene.k * 0.75,
    );
  }

  // Colors.
  static const _canvas = Color(0xFF5E7A4A);
  static const _canvasDark = Color(0xFF465E37);
  static const _canvasDoor = Color(0xFF2C3A23);
  static const _wood = Color(0xFFB98A57);
  static const _woodDark = Color(0xFF8A5F36);
  static const _log = Color(0xFF7A4E2A);
  static const _stone = Color(0xFF8C8C88);
  static const _grassFar = Color(0xFF6E9B4F);
  static const _grassNear = Color(0xFF5B8A3E);
  static const _dirt = Color(0xFFC9AE84);
  static const _pineGreen = Color(0xFF2F5D36);
  static const _pineFar = Color(0xFF4A7558);
  static const _hillFar = Color(0xFF7FA38E);
  static const _hillNear = Color(0xFF5E8A60);
  static const _shirt = Color(0xFFC8B68A);
  static const _pants = Color(0xFF3E4A2E);
  static const _neckerchief = Color(0xFFCE1126);
  static const _flameRed = Color(0xFFD9381E);
  static const _flameOrange = Color(0xFFF7801E);
  static const _flameYellow = Color(0xFFFFD34D);
  static const _skins = [
    Color(0xFFF1C9A5),
    Color(0xFFC68E63),
    Color(0xFF8D5A3B),
    Color(0xFFE0AC85),
    Color(0xFF6B4229),
  ];
  static const _hair = [
    Color(0xFF4A2F1B),
    Color(0xFF1F1A17),
    Color(0xFF8A5A2B),
    Color(0xFFD9B26B),
    Color(0xFF2B1D14),
  ];

  static final List<(double, double, double, double)> _stars = () {
    final random = math.Random(42);
    return [
      for (var i = 0; i < 90; i++)
        (
          random.nextDouble(),
          random.nextDouble(),
          0.6 + random.nextDouble() * 1.4,
          random.nextDouble() * math.pi * 2,
        ),
    ];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final hour = hourOf();
    final t = timeOf();
    final scene = _Scene(
      size,
      hour,
      t,
      seasonOf?.call() ?? CampSeason.of(DateTime.now()),
      occasionOf?.call() ?? CampOccasion.none,
    );
    canvas.clipRect(Offset.zero & size);

    _sky(canvas, scene);

    // The land is drawn in daylight colors, then darkened and warmed for the
    // time of day. Lights (fire, sun glow, lanterns) go on top afterwards.
    canvas.saveLayer(Offset.zero & size, Paint());
    _land(canvas, scene);
    _back(canvas, scene);
    _middle(canvas, scene);
    _front(canvas, scene);
    _weather(canvas, scene);
    final warmth = CampsiteClock.warmth(hour);
    if (warmth > 0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..color = const Color(0xFFFF8A3D).withValues(alpha: warmth * 0.35)
          ..blendMode = BlendMode.srcATop,
      );
    }
    final dark = CampsiteClock.darkness(hour);
    if (dark > 0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..color = const Color(0xFF0A1030).withValues(alpha: dark * 0.62)
          ..blendMode = BlendMode.srcATop,
      );
    }
    canvas.restore();

    _lights(canvas, scene);
  }

  // ---------------------------------------------------------------- sky

  void _sky(Canvas canvas, _Scene s) {
    final rect = Offset.zero & s.size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            CampsiteClock.skyTop(s.hour),
            CampsiteClock.skyBottom(s.hour),
          ],
          stops: [0, s.horizon / s.size.height],
        ).createShader(rect),
    );

    final dark = CampsiteClock.darkness(s.hour);
    if (dark > 0.2) {
      final starPaint = Paint();
      for (final (x, y, r, phase) in _stars) {
        final twinkle = 0.55 + 0.45 * math.sin(s.t * 1.7 + phase);
        starPaint.color = Colors.white.withValues(
          alpha: ((dark - 0.2) / 0.8 * twinkle).clamp(0.0, 1.0),
        );
        canvas.drawCircle(
          Offset(x * s.size.width, y * s.horizon * 0.85),
          r,
          starPaint,
        );
      }
    }

    final sun = CampsiteClock.sunProgress(s.hour);
    if (sun != null) {
      final center = _arc(s, sun);
      final low = (1 - math.sin(math.pi * sun.clamp(0.0, 1.0))).clamp(0.0, 1.0);
      final color = Color.lerp(
        const Color(0xFFFFF3B0),
        const Color(0xFFFF9A3C),
        low,
      )!;
      final r = 34 * s.k;
      canvas.drawCircle(
        center,
        r * 3,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withValues(alpha: 0.45), color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: center, radius: r * 3)),
      );
      canvas.drawCircle(center, r, Paint()..color = color);
    }

    final moon = CampsiteClock.moonProgress(s.hour);
    if (moon != null) {
      final center = _arc(s, moon);
      final r = 22 * s.k;
      canvas.drawCircle(
        center,
        r * 2.6,
        Paint()
          ..shader = RadialGradient(
            colors: [const Color(0x55DDE6FF), const Color(0x00DDE6FF)],
          ).createShader(Rect.fromCircle(center: center, radius: r * 2.6)),
      );
      canvas.drawCircle(center, r, Paint()..color = const Color(0xFFF2F0E1));
      final crater = Paint()..color = const Color(0xFFD9D5C3);
      canvas.drawCircle(center + Offset(-r * 0.3, -r * 0.2), r * 0.22, crater);
      canvas.drawCircle(center + Offset(r * 0.35, r * 0.25), r * 0.15, crater);
      canvas.drawCircle(center + Offset(-r * 0.1, r * 0.45), r * 0.1, crater);
    }

    // Clouds drift by in the daytime.
    final cloudAlpha = (1 - dark * 1.4).clamp(0.0, 1.0);
    if (cloudAlpha > 0) {
      final paint = Paint()
        ..color = Colors.white.withValues(alpha: 0.85 * cloudAlpha);
      for (final (start, y, k) in const [
        (0.1, 0.18, 1.0),
        (0.55, 0.1, 0.8),
        (0.8, 0.3, 0.6),
      ]) {
        final span = s.size.width + 300 * s.k;
        final x = ((start * span + s.t * 6 * k) % span) - 150 * s.k;
        _cloud(canvas, Offset(x, s.horizon * y + 20 * s.k), s.k * k, paint);
      }
    }
  }

  Offset _arc(_Scene s, double p) => Offset(
    s.size.width * (0.06 + 0.88 * p),
    s.horizon + 10 * s.k - math.sin(math.pi * p) * s.horizon * 0.78,
  );

  void _cloud(Canvas canvas, Offset at, double k, Paint paint) {
    for (final (dx, dy, r) in const [
      (0.0, 0.0, 26.0),
      (28.0, -10.0, 32.0),
      (58.0, 0.0, 24.0),
      (30.0, 8.0, 24.0),
    ]) {
      canvas.drawCircle(at + Offset(dx * k, dy * k), r * k, paint);
    }
  }

  // ---------------------------------------------------------------- land

  void _land(Canvas canvas, _Scene s) {
    final w = s.size.width;
    final h = s.size.height;

    Path hill(double base, double height, double wave, double phase) {
      final path = Path()..moveTo(0, h);
      for (var x = 0.0; x <= w + 10; x += 10) {
        path.lineTo(
          x,
          base -
              height *
                  (0.6 +
                      0.4 *
                          math.sin(x / (wave * s.k) + phase) *
                          math.cos(x / (wave * 1.7 * s.k))),
        );
      }
      return path
        ..lineTo(w, h)
        ..close();
    }

    final winter = s.season == CampSeason.winter;
    final (hillFar, hillNear, grassFar, grassNear) = switch (s.season) {
      CampSeason.spring => (
        _hillFar,
        const Color(0xFF66995F),
        const Color(0xFF79B04E),
        const Color(0xFF62993F),
      ),
      CampSeason.summer => (_hillFar, _hillNear, _grassFar, _grassNear),
      CampSeason.fall => (
        const Color(0xFF9AA37A),
        const Color(0xFF8A9460),
        const Color(0xFFA3A060),
        const Color(0xFF8C8A4E),
      ),
      CampSeason.winter => (
        const Color(0xFFC9D6DF),
        const Color(0xFFDCE4EC),
        const Color(0xFFF3F6FA),
        const Color(0xFFE2E9F1),
      ),
    };
    canvas.drawPath(
      hill(s.horizon, 90 * s.k, 160, 0.5),
      Paint()..color = hillFar,
    );
    // A far row of pines along the hills.
    final farPine = Paint()..color = _pineFar;
    for (var x = -10.0; x < w + 20; x += 26 * s.k) {
      final jitter = math.sin(x * 12.9898) * 0.5 + 0.5;
      _pine(
        canvas,
        Offset(x, s.horizon + 4 * s.k),
        s.k * (0.45 + 0.25 * jitter),
        farPine,
        snow: winter,
      );
    }
    canvas.drawPath(
      hill(s.horizon + 22 * s.k, 40 * s.k, 120, 2.0),
      Paint()..color = hillNear,
    );
    // Leafy trees: blossoms in spring, green in summer, orange and red in
    // fall, and bare in winter.
    for (var i = 0; i < s.leafyTrees.length; i++) {
      _leafyTree(canvas, s, s.leafyTrees[i], i);
    }

    // Grass (or snow), then the dirt of the campsite.
    final ground = Rect.fromLTRB(0, s.horizon + 14 * s.k, w, h);
    canvas.drawRect(
      ground,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [grassFar, grassNear],
        ).createShader(ground),
    );
    if (s.season == CampSeason.spring) {
      // Wildflowers in the grass.
      final flower = Paint();
      for (var i = 0; i < 60; i++) {
        final x = (math.sin(i * 91.7) * 0.5 + 0.5) * w;
        final y =
            s.horizon +
            30 * s.k +
            (math.sin(i * 47.3) * 0.5 + 0.5) * (h - s.horizon - 30 * s.k);
        flower.color = const [
          Color(0xFFFFFFFF),
          Color(0xFFFFE066),
          Color(0xFFF7A8C8),
        ][i % 3];
        canvas.drawCircle(Offset(x, y), 2.2 * s.k, flower);
      }
    }
    final dirt = Paint()
      ..color = (winter ? const Color(0xFFD3DCE6) : _dirt).withValues(
        alpha: 0.75,
      );
    canvas.drawOval(s.clearing, dirt);

    // Big pines at the edges. Phones have no room for them.
    if (s.narrow) return;
    final pine = Paint()..color = _pineGreen;
    for (final (x, k) in const [
      (0.015, 1.6),
      (0.045, 1.25),
      (0.97, 1.5),
      (0.995, 1.2),
      (0.42, 0.9),
    ]) {
      _pine(
        canvas,
        Offset(w * x, s.back - 4 * s.k),
        s.k * k,
        pine,
        snow: winter,
      );
    }
  }

  void _leafyTree(Canvas canvas, _Scene s, Offset at, int i) {
    final k = s.k * 0.75;
    final trunk = Paint()
      ..color = _woodDark
      ..strokeWidth = 5 * k
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(at, at + Offset(0, -34 * k), trunk);
    if (s.season == CampSeason.winter) {
      // Bare branches, with a little snow.
      final branch = Paint()
        ..color = _woodDark
        ..strokeWidth = 2.2 * k
        ..strokeCap = StrokeCap.round;
      for (final (dx, dy, ex, ey) in const [
        (0.0, -20.0, -16.0, -40.0),
        (0.0, -26.0, 15.0, -46.0),
        (0.0, -34.0, -4.0, -56.0),
        (-8.0, -30.0, -22.0, -34.0),
        (7.0, -36.0, 22.0, -40.0),
      ]) {
        canvas.drawLine(
          at + Offset(dx * k, dy * k),
          at + Offset(ex * k, ey * k),
          branch,
        );
      }
      return;
    }
    final colors = switch (s.season) {
      CampSeason.spring => const [Color(0xFF8FCB6A), Color(0xFF7DBE5B)],
      CampSeason.summer => const [Color(0xFF4F8A3F), Color(0xFF437A35)],
      _ => const [Color(0xFFE0702A), Color(0xFFC9442B), Color(0xFFE8B43A)],
    };
    final leaf = Paint()..color = colors[i % colors.length];
    for (final (dx, dy, r) in const [
      (0.0, -48.0, 18.0),
      (-14.0, -38.0, 14.0),
      (14.0, -38.0, 14.0),
    ]) {
      canvas.drawCircle(at + Offset(dx * k, dy * k), r * k, leaf);
    }
    if (s.season == CampSeason.spring) {
      final blossom = Paint()..color = const Color(0xFFF7C6D9);
      for (var j = 0; j < 7; j++) {
        canvas.drawCircle(
          at +
              Offset(
                math.sin(j * 2.4 + i) * 16 * k,
                (-44 + math.cos(j * 1.7 + i) * 10) * k,
              ),
          2.2 * k,
          blossom,
        );
      }
    }
  }

  /// Snow falling in winter, leaves drifting down in fall.
  void _weather(Canvas canvas, _Scene s) {
    final w = s.size.width;
    final h = s.size.height;
    if (s.season == CampSeason.winter) {
      final flake = Paint()..color = Colors.white.withValues(alpha: 0.9);
      for (var i = 0; i < 80; i++) {
        final speed = 0.05 + (math.sin(i * 7.1) * 0.5 + 0.5) * 0.05;
        final y = ((s.t * speed + (math.sin(i * 3.3) * 0.5 + 0.5)) % 1) * h;
        final x =
            (math.sin(i * 12.9) * 0.5 + 0.5) * w +
            math.sin(s.t * 0.8 + i) * 10 * s.k;
        canvas.drawCircle(Offset(x, y), (1.2 + (i % 3) * 0.7) * s.k, flake);
      }
    } else if (s.season == CampSeason.fall) {
      for (var i = 0; i < 16; i++) {
        final speed = 0.04 + (math.sin(i * 5.7) * 0.5 + 0.5) * 0.03;
        final p = (s.t * speed + (math.sin(i * 2.9) * 0.5 + 0.5)) % 1;
        final x =
            (math.sin(i * 17.3) * 0.5 + 0.5) * w +
            math.sin(s.t * 1.3 + i) * 24 * s.k;
        canvas.save();
        canvas.translate(x, s.horizon * 0.5 + p * (h - s.horizon * 0.5));
        canvas.rotate(s.t * 1.5 + i);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 7 * s.k, height: 4 * s.k),
          Paint()
            ..color = const [
              Color(0xFFE0702A),
              Color(0xFFC9442B),
              Color(0xFFE8B43A),
            ][i % 3],
        );
        canvas.restore();
      }
    }
  }

  void _pine(
    Canvas canvas,
    Offset base,
    double k,
    Paint paint, {
    bool snow = false,
  }) {
    canvas.drawRect(
      Rect.fromLTWH(base.dx - 3 * k, base.dy - 14 * k, 6 * k, 14 * k),
      Paint()..color = _woodDark,
    );
    for (var i = 0; i < 3; i++) {
      final bottom = base.dy - 10 * k - i * 22 * k;
      final half = (30 - i * 7) * k;
      canvas.drawPath(
        Path()
          ..moveTo(base.dx - half, bottom)
          ..lineTo(base.dx, bottom - 40 * k)
          ..lineTo(base.dx + half, bottom)
          ..close(),
        paint,
      );
      if (snow) {
        canvas.drawPath(
          Path()
            ..moveTo(base.dx - half * 0.45, bottom - 22 * k)
            ..lineTo(base.dx, bottom - 40 * k)
            ..lineTo(base.dx + half * 0.45, bottom - 22 * k)
            ..close(),
          Paint()..color = const Color(0xFFF7FAFD),
        );
      }
    }
  }

  // ---------------------------------------------------------------- rows

  /// The tents along the back of camp, the flagpole, and the adult leader
  /// walking around behind everything.
  void _back(Canvas canvas, _Scene s) {
    _occasionFar(canvas, s);
    // On a campout weekend, more tents fill the field behind camp.
    if (s.occasion == CampOccasion.campout) {
      for (final tent in s.campoutTents) {
        _at(canvas, tent.at, tent.k, () {
          _domeTent(canvas, tent.fly!);
          if (s.season == CampSeason.winter) _snowOnTent(canvas, tent);
        });
      }
    }
    for (final tent in s.tents) {
      _at(canvas, tent.at, tent.k, () {
        if (tent.fly == null) {
          _wallTent(canvas);
        } else {
          _domeTent(canvas, tent.fly!);
        }
        if (s.season == CampSeason.winter) _snowOnTent(canvas, tent);
      });
    }
    if (s.occasion == CampOccasion.courtOfHonor) _banner(canvas, s);
    _occasionBack(canvas, s);
    _at(canvas, s.flagpole, s.k * 0.85, () {
      _flagpole(canvas, s);
      final patrol = leadingPatrol;
      if (patrol != null && s.activity != CampActivity.quiet) {
        _patrolFlag(canvas, s, patrol);
      }
      if (s.activity == CampActivity.sunrise ||
          s.activity == CampActivity.sunset) {
        _flagTeam(canvas, s);
      }
    });
    // Late at night the leader is in their tent like everyone else.
    if (s.activity != CampActivity.night && s.activity != CampActivity.quiet) {
      _leader(canvas, s);
    }
  }

  void _snowOnTent(Canvas canvas, _Tent tent) {
    final snow = Paint()..color = const Color(0xFFF7FAFD);
    if (tent.fly == null) {
      canvas.drawPath(
        Path()
          ..moveTo(-82, -73)
          ..lineTo(0, -128)
          ..lineTo(82, -73)
          ..lineTo(70, -76)
          ..lineTo(0, -119)
          ..lineTo(-70, -76)
          ..close(),
        snow,
      );
    } else {
      canvas.save();
      canvas.clipPath(
        Path()
          ..moveTo(-66, 0)
          ..cubicTo(-66, -78, 66, -78, 66, 0)
          ..close(),
      );
      canvas.drawOval(const Rect.fromLTRB(-60, -78, 60, -46), snow);
      canvas.restore();
    }
  }

  /// A Court of Honor banner strung between two poles, with bunting.
  void _banner(
    Canvas canvas,
    _Scene s, {
    String text = 'COURT OF HONOR TONIGHT',
    Color board = const Color(0xFF003366),
  }) {
    final (x0, x1, y) = s.banner;
    final k = s.k;
    final pole = Paint()
      ..color = _woodDark
      ..strokeWidth = 4 * k;
    canvas.drawLine(Offset(x0, s.back), Offset(x0, y - 14 * k), pole);
    canvas.drawLine(Offset(x1, s.back), Offset(x1, y - 14 * k), pole);
    final rope = Paint()
      ..color = const Color(0xFFE8DFC8)
      ..strokeWidth = 1.2 * k;
    canvas.drawLine(Offset(x0, y - 12 * k), Offset(x1, y - 12 * k), rope);
    // Bunting: red, white and blue triangles.
    final flags = ((x1 - x0) / (16 * k)).floor();
    for (var i = 0; i < flags; i++) {
      final fx = x0 + (i + 0.5) * (x1 - x0) / flags;
      canvas.drawPath(
        Path()
          ..moveTo(fx - 5 * k, y - 12 * k)
          ..lineTo(fx + 5 * k, y - 12 * k)
          ..lineTo(fx, y - 2 * k)
          ..close(),
        Paint()
          ..color = const [
            Color(0xFFCE1126),
            Color(0xFFFFFFFF),
            Color(0xFF003F87),
          ][i % 3],
      );
    }
    final sign = Rect.fromLTRB(x0 + 10 * k, y, x1 - 10 * k, y + 30 * k);
    canvas.drawRRect(
      RRect.fromRectAndRadius(sign, Radius.circular(4 * k)),
      Paint()..color = board,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(sign.deflate(2.5 * k), Radius.circular(3 * k)),
      Paint()
        ..color = const Color(0xFFFFCC00)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 * k,
    );
    _text(canvas, text, sign, Colors.white);
  }

  /// [text] centered in [box], as big as fits.
  void _text(Canvas canvas, String text, Rect box, Color color) {
    var size = box.height * 0.5;
    late TextPainter painter;
    for (var i = 0; i < 6; i++) {
      painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: size,
            fontWeight: FontWeight.bold,
            letterSpacing: size * 0.08,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      if (painter.width <= box.width * 0.92) break;
      size *= box.width * 0.9 / painter.width;
    }
    painter.paint(
      canvas,
      box.center - Offset(painter.width / 2, painter.height / 2),
    );
  }

  /// A wooden sign for a day with no meeting.
  void _noMeetingSign(Canvas canvas, _Scene s) {
    final at = s.sign;
    final k = s.k;
    final post = Paint()
      ..color = _woodDark
      ..strokeWidth = 5 * k;
    canvas.drawLine(
      at + Offset(-30 * k, 0),
      at + Offset(-30 * k, -58 * k),
      post,
    );
    canvas.drawLine(at + Offset(30 * k, 0), at + Offset(30 * k, -58 * k), post);
    final board = Rect.fromCenter(
      center: at + Offset(0, -50 * k),
      width: 96 * k,
      height: 34 * k,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(board, Radius.circular(3 * k)),
      Paint()..color = _wood,
    );
    _text(
      canvas,
      'NO MEETING',
      board.topLeft & Size(board.width, board.height / 2 + 2 * k),
      const Color(0xFF3A2A20),
    );
    _text(
      canvas,
      'TODAY',
      Rect.fromLTRB(
        board.left,
        board.center.dy - 2 * k,
        board.right,
        board.bottom,
      ),
      const Color(0xFF3A2A20),
    );
  }

  /// The adult leader, walking slowly around camp until bedtime. At the
  /// bonfire they carry a flashlight.
  void _leader(Canvas canvas, _Scene s) {
    final (at, out, stride) = _leaderAt(s);
    _at(canvas, at, s.k * 0.9, () {
      _person(
        canvas,
        2,
        pose: _Pose.stand,
        walk: stride,
        facingRight: out,
        adult: true,
        arms: s.activity == CampActivity.bonfire ? (1.0, 0.3) : null,
        flashlight: s.activity == CampActivity.bonfire,
      );
    });
  }

  (Offset, bool, double) _leaderAt(_Scene s) {
    final (x, out, stride) = _pace(
      s.t + 7,
      s.size.width * 0.04,
      s.size.width * 0.96,
      s.k * 22,
      s.k * 0.9 * _adultScale,
    );
    return (Offset(x, s.back + 12 * s.k), out, stride);
  }

  /// How far down the pole the flag is (0 at the top, 1 at the bottom), or
  /// null when it isn't on the pole. It's raised from 6:06 to 7 AM and
  /// lowered from 7 to 7:54 PM, and folded either side of that.
  static double? _flagDown(double hour) {
    final h = hour % 24;
    if (h < 6.1 || h >= 19.9) return null;
    if (h < 7) return 1 - (h - 6.1) / 0.9;
    if (h < 19) return 0;
    return (h - 19) / 0.9;
  }

  /// Two Scouts at the flagpole: one hauls the rope hand over hand while
  /// the other handles the flag. At sunrise they unfold it, raise it and
  /// salute; at sunset they lower it and fold it.
  void _flagTeam(Canvas canvas, _Scene s) {
    final down = _flagDown(s.hour);
    final raising = s.activity == CampActivity.sunrise;
    final folded = down == null;
    const k = 0.9 / 0.85;
    final pull = folded ? 0.0 : math.sin(s.t * 3);
    canvas.drawLine(
      const Offset(2.5, -172),
      const Offset(1, -78),
      Paint()
        ..color = const Color(0xFFE8DFC8)
        ..strokeWidth = 1,
    );
    _at(canvas, const Offset(-16, 0), k, () {
      _person(
        canvas,
        0,
        pose: _Pose.stand,
        hat: true,
        arms: folded ? (0.3, 0.2) : (2.5 + 0.35 * pull, 2.5 - 0.35 * pull),
      );
    });
    final (double, double) arms;
    if (folded) {
      arms = (1.4, 1.3);
    } else if (raising && down < 0.45) {
      // Up high: a salute as it reaches the top.
      arms = (2.9, 0.2);
    } else {
      // Guiding the flag while it's low.
      final reach = ((down - 0.55) / 0.3).clamp(0.0, 1.0);
      arms = (0.4 + reach * 1.9, 0.3 + reach * 1.7);
    }
    _at(canvas, const Offset(26, 2), k, () {
      _person(
        canvas,
        4,
        pose: _Pose.stand,
        facingRight: false,
        arms: arms,
        foldedFlag: folded,
      );
    });
  }

  /// Scouts out and about in the middle of camp.
  void _middle(Canvas canvas, _Scene s) {
    final k = s.k * 0.9;
    _occasionMiddle(canvas, s);
    switch (s.activity) {
      case CampActivity.sunrise:
        // Scouts just coming out of their tents...
        for (final (tent, delay, look, hat) in const [
          (0, 0.0, 1, false),
          (1, 3.0, 2, true),
          (2, 5.5, 4, false),
        ]) {
          _comingOut(canvas, s, s.tents[tent], s.t + delay, look, hat);
        }
        // ...and one already up, pacing and yawning.
        final at = s.yawner;
        _walker(
          canvas,
          s,
          at.dx,
          at.dy,
          k,
          0,
          yawning: true,
          range: s.narrow ? 40 : 70,
        );
      case CampActivity.morning:
        // Two Scouts play baseball on the left while two do bookwork.
        _baseball(canvas, s, k);
        _bookwork(canvas, s, s.bench, k);
      case CampActivity.afternoon:
        final (left, leftRange) = s.leftWalk;
        _walker(canvas, s, left.dx, left.dy + 2 * s.k, k, 4, range: leftRange);
        final (x0, x1) = s.frisbee;
        _frisbee(canvas, s, x0, x1, s.middle, k);
      case CampActivity.quiet:
        _noMeetingSign(canvas, s);
      default:
        break;
    }
  }

  /// The trailer, camp kitchen and fire pit at the front.
  void _front(Canvas canvas, _Scene s) {
    final snow = s.season == CampSeason.winter;
    _at(canvas, s.trailer, s.k, () {
      _trailer(canvas, s);
      if (snow) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(-92, -121, 94, -113),
            const Radius.circular(4),
          ),
          Paint()..color = const Color(0xFFF7FAFD),
        );
      }
    });
    _at(canvas, s.kitchen, s.k, () {
      _kitchen(canvas, s);
      if (snow) {
        canvas.drawPath(
          Path()
            ..moveTo(-142, -114)
            ..lineTo(0, -152)
            ..lineTo(142, -114),
          Paint()
            ..color = const Color(0xFFF7FAFD)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4,
        );
      }
    });
    _at(canvas, s.firePit, s.k, () => _firePit(canvas, s));
    _at(canvas, s.woodPile, s.k, () => _woodPile(canvas));
    _occasionFront(canvas, s);
    if (s.activity == CampActivity.sunset) _stackingWood(canvas, s);
  }

  /// Firewood stacked beside the fire pit.
  void _woodPile(Canvas canvas) {
    _shadow(canvas, 90);
    final bark = Paint()..color = _log;
    final end = Paint()..color = const Color(0xFFD9B98A);
    final ring = Paint()
      ..color = const Color(0xFFAD8A5C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final (row, count) in const [(0, 4), (1, 3), (2, 2)]) {
      for (var i = 0; i < count; i++) {
        final center = Offset((i - (count - 1) / 2) * 15, -7 - row * 12.5);
        canvas.drawCircle(center, 7, bark);
        canvas.drawCircle(center, 5.4, end);
        canvas.drawCircle(center, 2.6, ring);
      }
    }
  }

  /// At sunset, Scouts carry wood in from off to the side, stack it on the
  /// pile and walk back off for more.
  void _stackingWood(Canvas canvas, _Scene s) {
    final k = s.k;
    final pile = s.woodPile;
    final offscreen = s.size.width + 40 * k;
    final stop = pile.dx + 38 * k;
    final speed = 34 * k;
    final walkTime = (offscreen - stop) / speed;
    const stackTime = 2.4;
    const away = 1.5;
    final cycle = 2 * walkTime + stackTime + away;
    final strideLength = _strideUnits * _personScale * k;
    for (final (look, delay, dy, hat) in [
      (3, 0.0, -6.0, false),
      (0, cycle / 2, 6.0, true),
    ]) {
      final c = (s.t + delay) % cycle;
      final y = pile.dy + dy * k;
      if (c < walkTime) {
        // Walking in with an armful of wood.
        final x = offscreen - c * speed;
        _at(canvas, Offset(x, y), k, () {
          _person(
            canvas,
            look,
            pose: _Pose.carry,
            walk: c * speed / strideLength * 2 * math.pi,
            facingRight: false,
            hat: hat,
          );
        });
      } else if (c < walkTime + stackTime) {
        // Lowering the wood onto the pile, then straightening up.
        final u = (c - walkTime) / stackTime;
        final reach = u < 0.5 ? 0.7 + u * 0.8 : 1.1 - (u - 0.5) * 1.6;
        _at(canvas, Offset(stop, y), k, () {
          _person(
            canvas,
            look,
            pose: _Pose.stand,
            arms: (reach, reach * 0.9),
            logs: u < 0.5,
            facingRight: false,
            hat: hat,
          );
        });
      } else if (c < 2 * walkTime + stackTime) {
        // Back off for more.
        final d = (c - walkTime - stackTime) * speed;
        _at(canvas, Offset(stop + d, y), k, () {
          _person(
            canvas,
            look,
            pose: _Pose.stand,
            walk: d / strideLength * 2 * math.pi,
            hat: hat,
          );
        });
      }
    }
  }

  /// A Scout ducking out of a tent at [x], stretching, then heading off
  /// into camp.
  void _comingOut(
    Canvas canvas,
    _Scene s,
    _Tent tent,
    double t,
    int look,
    bool hat,
  ) {
    const cycle = 10.0;
    final c = t % cycle;
    final k = s.k * 0.9;
    final x = tent.at.dx;
    final door = tent.at.dy - (tent.fly == null ? 14 * tent.k : 0);
    final out = tent.at.dy + 26 * s.k;
    final strideLength = _strideUnits * _personScale * k;
    double alpha = 1;
    Offset at;
    double? walk;
    var pose = _Pose.stand;
    var facingRight = true;
    double mouth = 0;
    if (c < 1.4) {
      // Ducking out through the door.
      alpha = c / 1.4;
      at = Offset(x, door);
    } else if (c < 3.4) {
      final u = (c - 1.4) / 2;
      at = Offset(x + u * 22 * s.k, door + (out - door) * u);
      walk = u * 40 * s.k / strideLength * 2 * math.pi;
    } else if (c < 6.6) {
      at = Offset(x + 22 * s.k, out);
      pose = _Pose.stretch;
      mouth = math.max(0, math.sin((c - 3.4) / 3.2 * math.pi));
    } else {
      final u = (c - 6.6) / (cycle - 6.6);
      final d = u * 70 * s.k;
      at = Offset(x + 22 * s.k - d, out + 4 * s.k * u);
      walk = d / strideLength * 2 * math.pi;
      facingRight = false;
      alpha = (1 - u) / 0.35;
    }
    alpha = alpha.clamp(0.0, 1.0);
    if (alpha <= 0) return;
    canvas.saveLayer(
      null,
      Paint()..color = Colors.black.withValues(alpha: alpha),
    );
    _at(canvas, at, k, () {
      _person(
        canvas,
        look,
        pose: pose,
        walk: walk,
        facingRight: facingRight,
        hat: hat,
        mouth: mouth,
      );
    });
    canvas.restore();
  }

  /// Two Scouts on a log with a handbook, talking over their bookwork.
  void _bookwork(Canvas canvas, _Scene s, Offset at, double k) {
    _at(canvas, at, k, () {
      _shadow(canvas, 100);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTRB(-44, -14, 44, 0),
          const Radius.circular(7),
        ),
        Paint()..color = _log,
      );
      canvas.drawOval(
        const Rect.fromLTRB(37, -14, 46, 0),
        Paint()..color = const Color(0xFFD9B98A),
      );
    });
    // They take turns talking: the speaker's mouth moves and their hand
    // gestures; the listener nods along.
    final turn = (s.t / 2.6).floor().isEven;
    final talk = (math.sin(s.t * 13) * 0.5 + 0.5);
    final nod = math.sin(s.t * 4).clamp(0.0, 1.0) * 1.5;
    _at(canvas, at + Offset(-24 * k, -14 * k), k, () {
      _person(
        canvas,
        2,
        pose: _Pose.sit,
        book: true,
        mouth: turn ? talk : 0,
        nod: turn ? 0 : nod,
      );
    });
    _at(canvas, at + Offset(24 * k, -14 * k), k, () {
      _person(
        canvas,
        1,
        pose: _Pose.sit,
        facingRight: false,
        hat: true,
        arms: turn ? null : (1.2 + 0.35 * math.sin(s.t * 5), 0.3),
        mouth: turn ? 0 : talk,
        nod: turn ? nod : 0,
      );
    });
  }

  void _at(Canvas canvas, Offset at, double k, VoidCallback draw) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(k);
    draw();
    canvas.restore();
  }

  void _shadow(Canvas canvas, double width) {
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: width, height: width * 0.12),
      Paint()..color = const Color(0x33000000),
    );
  }

  // ---------------------------------------------------------------- tents

  /// A green canvas wall tent on a wooden platform, like at summer camp.
  void _wallTent(Canvas canvas) {
    _shadow(canvas, 200);
    // Platform.
    canvas.drawRect(
      const Rect.fromLTRB(-92, -14, 92, 0),
      Paint()..color = _wood,
    );
    final grain = Paint()
      ..color = _woodDark
      ..strokeWidth = 1.5;
    canvas.drawLine(const Offset(-92, -7), const Offset(92, -7), grain);
    // Guy ropes.
    final rope = Paint()
      ..color = const Color(0xFFE8DFC8)
      ..strokeWidth = 1.2;
    canvas.drawLine(const Offset(-74, -80), const Offset(-108, 0), rope);
    canvas.drawLine(const Offset(74, -80), const Offset(108, 0), rope);
    // Walls and roof, seen from the front.
    canvas.drawPath(
      Path()
        ..moveTo(-70, -14)
        ..lineTo(-70, -78)
        ..lineTo(0, -122)
        ..lineTo(70, -78)
        ..lineTo(70, -14)
        ..close(),
      Paint()..color = _canvas,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-80, -74)
        ..lineTo(0, -126)
        ..lineTo(80, -74)
        ..lineTo(72, -70)
        ..lineTo(0, -116)
        ..lineTo(-72, -70)
        ..close(),
      Paint()..color = _canvasDark,
    );
    // The open door with its flaps tied back.
    canvas.drawPath(
      Path()
        ..moveTo(-22, -14)
        ..lineTo(-14, -84)
        ..lineTo(14, -84)
        ..lineTo(22, -14)
        ..close(),
      Paint()..color = _canvasDoor,
    );
    final flap = Paint()..color = _canvasDark;
    canvas.drawPath(
      Path()
        ..moveTo(-14, -84)
        ..lineTo(-30, -14)
        ..lineTo(-22, -14)
        ..close(),
      flap,
    );
    canvas.drawPath(
      Path()
        ..moveTo(14, -84)
        ..lineTo(30, -14)
        ..lineTo(22, -14)
        ..close(),
      flap,
    );
  }

  /// A dome tent with its rain fly.
  void _domeTent(Canvas canvas, Color fly) {
    _shadow(canvas, 150);
    final body = Path()
      ..moveTo(-66, 0)
      ..cubicTo(-66, -78, 66, -78, 66, 0)
      ..close();
    canvas.drawPath(body, Paint()..color = fly);
    final pole = Paint()
      ..color = Color.lerp(fly, Colors.black, 0.35)!
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawPath(
      Path()
        ..moveTo(-66, 0)
        ..cubicTo(-40, -76, 30, -70, 50, -6),
      pole,
    );
    canvas.drawPath(
      Path()
        ..moveTo(66, 0)
        ..cubicTo(40, -76, -30, -70, -50, -6),
      pole,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-24, 0)
        ..cubicTo(-24, -44, 24, -44, 24, 0)
        ..close(),
      Paint()..color = Color.lerp(fly, Colors.black, 0.55)!,
    );
  }

  /// The leading patrol's flag on its patrol staff, beside the flagpole:
  /// a forked pennant in the patrol's own color with its name, and a gold
  /// star on top for first place.
  void _patrolFlag(Canvas canvas, _Scene s, String patrol) {
    const x = -34.0;
    canvas.drawRect(
      const Rect.fromLTRB(x - 1.6, -96, x + 1.6, 0),
      Paint()..color = const Color(0xFF8B5A2B),
    );
    // The patrol's color, the same every time for the same name.
    const colors = [
      Color(0xFF2E7D32),
      Color(0xFF1565C0),
      Color(0xFF6A1B9A),
      Color(0xFFC62828),
      Color(0xFFEF6C00),
      Color(0xFF00838F),
    ];
    final color =
        colors[patrol.codeUnits.fold(0, (a, b) => a + b) % colors.length];
    double wave(double along) =>
        math.sin(along / 9 - s.t * 3.4) * 2.2 * (along / 50);
    const top = -94.0;
    const height = 26.0;
    const length = 52.0;
    final flag = Path()..moveTo(x - 1.6, top);
    for (var along = 0.0; along <= length; along += 4) {
      flag.lineTo(x - 1.6 - along, top + wave(along));
    }
    // A swallowtail at the end.
    flag.lineTo(x - 1.6 - length + 10, top + height / 2 + wave(length));
    for (var along = length; along >= 0; along -= 4) {
      flag.lineTo(x - 1.6 - along, top + height + wave(along));
    }
    flag.close();
    canvas.drawPath(flag, Paint()..color = color);
    canvas.drawPath(
      flag,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    final name = TextPainter(
      text: TextSpan(
        text: patrol.toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 8,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: length - 14);
    name.paint(
      canvas,
      Offset(
        x - 4 - (length - 10) / 2 - name.width / 2,
        top + height / 2 - name.height / 2 + wave(length / 2),
      ),
    );
    // A gold star on top of the staff: first place.
    final star = Path();
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? 5.0 : 2.2;
      final a = -math.pi / 2 + i * math.pi / 5;
      final point = Offset(x + r * math.cos(a), -101 + r * math.sin(a));
      i == 0
          ? star.moveTo(point.dx, point.dy)
          : star.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(star..close(), Paint()..color = const Color(0xFFFFC72C));
  }

  void _flagpole(Canvas canvas, _Scene s) {
    canvas.drawRect(
      const Rect.fromLTRB(-2.5, -170, 2.5, 0),
      Paint()..color = const Color(0xFFD9D9D9),
    );
    canvas.drawCircle(const Offset(0, -172), 4, Paint()..color = _flameYellow);
    // Raised at sunrise, flown all day, lowered at sunset. Nobody raises it
    // on a No Meeting day.
    final down = _flagDown(s.hour);
    if (down == null || s.activity == CampActivity.quiet) return;
    const width = 64.0;
    const height = 38.0;
    final top = -166.0 + down * 96;
    double wave(double x) => math.sin(x / 10 - s.t * 3) * 3 * (x / width);
    final stripe = Paint();
    for (var i = 0; i < 7; i++) {
      stripe.color = i.isEven ? const Color(0xFFB22234) : Colors.white;
      final y0 = top + i * height / 7;
      final y1 = y0 + height / 7 + 0.5;
      final path = Path()..moveTo(2.5, y0);
      for (var x = 0.0; x <= width; x += 4) {
        path.lineTo(2.5 + x, y0 + wave(x));
      }
      for (var x = width; x >= 0; x -= 4) {
        path.lineTo(2.5 + x, y1 + wave(x));
      }
      canvas.drawPath(path..close(), stripe);
    }
    final canton = Path()..moveTo(2.5, top);
    for (var x = 0.0; x <= width * 0.42; x += 4) {
      canton.lineTo(2.5 + x, top + wave(x));
    }
    for (var x = width * 0.42; x >= 0; x -= 4) {
      canton.lineTo(2.5 + x, top + height * 4 / 7 + wave(x));
    }
    canvas.drawPath(canton..close(), Paint()..color = const Color(0xFF3C3B6E));
  }

  /// The troop's equipment trailer. In the afternoon its door is open and a
  /// Scout is inside sorting gear.
  void _trailer(Canvas canvas, _Scene s) {
    _shadow(canvas, 220);
    final metal = Paint()
      ..color = const Color(0xFF555B61)
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(-92, -30), const Offset(-132, -24), metal);
    canvas.drawCircle(const Offset(-134, -24), 5, metal);
    canvas.drawLine(const Offset(-124, -24), const Offset(-124, 0), metal);
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        const Rect.fromLTRB(-94, -116, 96, -22),
        topLeft: const Radius.circular(18),
        topRight: const Radius.circular(10),
        bottomLeft: const Radius.circular(4),
        bottomRight: const Radius.circular(4),
      ),
      Paint()..color = const Color(0xFFF4F4F0),
    );
    canvas.drawRect(
      const Rect.fromLTRB(-94, -60, 96, -50),
      Paint()..color = const Color(0xFFCE1126),
    );
    canvas.drawRect(
      const Rect.fromLTRB(-94, -50, 96, -42),
      Paint()..color = const Color(0xFF003F87),
    );
    final outline = Paint()
      ..color = const Color(0xFFB9BAB4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    const doorway = Rect.fromLTRB(-70, -104, -10, -30);
    if (s.activity == CampActivity.afternoon) {
      // Inside: shelves of gear bins, and a Scout walking around.
      canvas.drawRect(doorway, Paint()..color = const Color(0xFF3A3F45));
      final shelfLine = Paint()
        ..color = const Color(0xFF6E7378)
        ..strokeWidth = 2;
      for (final y in const [-88.0, -64.0]) {
        canvas.drawLine(Offset(-70, y), Offset(-10, y), shelfLine);
        for (final (x, c) in const [
          (-66.0, Color(0xFF2F6FB5)),
          (-50.0, Color(0xFFE5732E)),
          (-34.0, Color(0xFF2F6B3A)),
        ]) {
          canvas.drawRect(
            Rect.fromLTWH(x, y - 10, 13, 10),
            Paint()..color = c.withValues(alpha: 0.85),
          );
        }
      }
      canvas.save();
      canvas.clipRect(doorway);
      final (x, out, stride) = _pace(s.t, -58, -22, 9, 0.85);
      _at(canvas, Offset(x, -30), 0.85, () {
        _person(canvas, 1, pose: _Pose.stand, walk: stride, facingRight: out);
      });
      canvas.restore();
      // The door, swung open.
      canvas.drawPath(
        Path()
          ..moveTo(-70, -104)
          ..lineTo(-100, -98)
          ..lineTo(-100, -36)
          ..lineTo(-70, -30)
          ..close(),
        Paint()..color = const Color(0xFFE4E4DE),
      );
      canvas.drawCircle(const Offset(-94, -66), 3, metal);
      canvas.drawRect(doorway, outline);
    } else {
      canvas.drawRect(doorway, outline);
      canvas.drawCircle(const Offset(-20, -68), 3, metal);
    }
    // Fender and wheel.
    canvas.drawArc(
      const Rect.fromLTRB(16, -48, 76, 12),
      math.pi,
      math.pi,
      true,
      Paint()..color = const Color(0xFF2B2E31),
    );
    canvas.drawCircle(
      const Offset(46, -14),
      18,
      Paint()..color = const Color(0xFF1E2023),
    );
    canvas.drawCircle(
      const Offset(46, -14),
      8,
      Paint()..color = const Color(0xFFA7ABAF),
    );
  }

  // ---------------------------------------------------------------- kitchen

  /// The patrol kitchen: a dining fly over a table, a camp stove and a
  /// chuck box. During meals a cook is at the stove and Scouts wait to eat.
  void _kitchen(Canvas canvas, _Scene s) {
    final activity = s.activity;
    _shadow(canvas, 320);
    final rope = Paint()
      ..color = const Color(0xFFE8DFC8)
      ..strokeWidth = 1.2;
    canvas.drawLine(const Offset(-140, -116), const Offset(-176, 0), rope);
    canvas.drawLine(const Offset(140, -116), const Offset(176, 0), rope);
    final pole = Paint()
      ..color = const Color(0xFF6E6E68)
      ..strokeWidth = 3;
    canvas.drawLine(const Offset(-124, -118), const Offset(-124, 0), pole);
    canvas.drawLine(const Offset(124, -118), const Offset(124, 0), pole);
    canvas.drawLine(const Offset(0, -150), const Offset(0, -120), pole);
    // The dining fly.
    final fly = Path()
      ..moveTo(-142, -114)
      ..lineTo(0, -152)
      ..lineTo(142, -114);
    for (var x = 142.0; x >= -142; x -= 20) {
      fly.quadraticBezierTo(x - 10, -104, x - 20, -110);
    }
    canvas.drawPath(fly..close(), Paint()..color = const Color(0xFF8B9467));

    // Cooler and chuck box.
    canvas.drawRect(
      const Rect.fromLTRB(-150, -24, -116, 0),
      Paint()..color = const Color(0xFF2F6FB5),
    );
    canvas.drawRect(
      const Rect.fromLTRB(-152, -28, -114, -22),
      Paint()..color = Colors.white,
    );
    canvas.drawRect(
      const Rect.fromLTRB(46, -74, 108, 0),
      Paint()..color = const Color(0xFF9C6B3E),
    );
    final shelf = Paint()
      ..color = _woodDark
      ..strokeWidth = 2;
    canvas.drawLine(const Offset(46, -50), const Offset(108, -50), shelf);
    canvas.drawLine(const Offset(46, -26), const Offset(108, -26), shelf);
    for (final (x, c) in const [
      (52.0, Color(0xFFCE1126)),
      (64.0, Color(0xFFFFCC00)),
      (78.0, Color(0xFF2F6FB5)),
      (92.0, Color(0xFFE5732E)),
    ]) {
      canvas.drawRect(Rect.fromLTWH(x, -66, 9, 16), Paint()..color = c);
      canvas.drawRect(Rect.fromLTWH(x + 3, -42, 9, 16), Paint()..color = c);
    }

    // A helper behind the table, stirring at the stove.
    if (activity.cooking) {
      final stir = math.sin(s.t * 6);
      final arm = 1.5 + 0.25 * stir;
      _at(canvas, const Offset(-6, -2), 0.95, () {
        _person(
          canvas,
          3,
          pose: _Pose.stand,
          facingRight: false,
          arms: (arm, 1.1),
          hat: activity != CampActivity.dinner,
        );
      });
      final hand = Offset(
        -6 - (2 + math.sin(arm) * 18) * 1.14,
        -2 + (-46 + math.cos(arm) * 18) * 1.14,
      );
      canvas.drawLine(
        hand,
        Offset(-50 + 5 * stir, -70),
        Paint()
          ..color = const Color(0xFF8A6A42)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }

    // The table, with the stove on it.
    final wood = Paint()..color = _wood;
    canvas.drawRect(const Rect.fromLTRB(-100, -50, 30, -43), wood);
    final leg = Paint()
      ..color = _woodDark
      ..strokeWidth = 4;
    canvas.drawLine(const Offset(-92, -43), const Offset(-92, 0), leg);
    canvas.drawLine(const Offset(22, -43), const Offset(22, 0), leg);
    canvas.drawRect(
      const Rect.fromLTRB(-90, -64, -30, -50),
      Paint()..color = const Color(0xFF2F6B3A),
    );
    canvas.drawLine(
      const Offset(-90, -64),
      const Offset(-30, -64),
      Paint()
        ..color = const Color(0xFF1E2023)
        ..strokeWidth = 2,
    );

    final dark = Paint()..color = const Color(0xFF1E2023);
    switch (activity) {
      case CampActivity.breakfast:
        // Eggs in the pan and a stack of pancakes.
        canvas.drawOval(const Rect.fromLTRB(-84, -72, -40, -64), dark);
        canvas.drawLine(
          const Offset(-42, -68),
          const Offset(-20, -72),
          Paint()
            ..color = const Color(0xFF1E2023)
            ..strokeWidth = 3,
        );
        for (final x in const [-72.0, -54.0]) {
          canvas.drawOval(
            Rect.fromCenter(center: Offset(x, -71), width: 15, height: 6),
            Paint()..color = Colors.white,
          );
          canvas.drawCircle(
            Offset(x, -72),
            2.6,
            Paint()..color = const Color(0xFFFFC21F),
          );
        }
        _plate(canvas, -6);
        for (var i = 0; i < 4; i++) {
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(-6, -55 - i * 3.5),
              width: 24,
              height: 5,
            ),
            Paint()..color = const Color(0xFFC98B43),
          );
        }
      case CampActivity.lunch:
        // Hot dogs on the griddle and buns ready.
        canvas.drawRect(const Rect.fromLTRB(-88, -68, -32, -64), dark);
        for (final x in const [-80.0, -66.0, -52.0]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x, -73, 11, 5),
              const Radius.circular(3),
            ),
            Paint()..color = const Color(0xFFB5523B),
          );
        }
        _plate(canvas, -6);
        for (final x in const [-12.0, 0.0]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x - 5, -59, 11, 6),
              const Radius.circular(3),
            ),
            Paint()..color = const Color(0xFFE2B36A),
          );
        }
      case CampActivity.dinner:
        // A Dutch oven of stew.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(-82, -86, -38, -64),
            const Radius.circular(5),
          ),
          dark,
        );
        canvas.drawRect(
          const Rect.fromLTRB(-86, -90, -34, -86),
          Paint()..color = const Color(0xFF34373B),
        );
        canvas.drawArc(
          const Rect.fromLTRB(-78, -108, -42, -82),
          math.pi,
          math.pi,
          false,
          Paint()
            ..color = const Color(0xFF6E6E68)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
        _plate(canvas, -10);
        _plate(canvas, 10);
      default:
        // Nothing cooking: the coffee pot waits on the stove.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(-70, -84, -52, -64),
            const Radius.circular(3),
          ),
          Paint()..color = const Color(0xFF8A9097),
        );
        canvas.drawLine(
          const Offset(-52, -78),
          const Offset(-45, -74),
          Paint()
            ..color = const Color(0xFF8A9097)
            ..strokeWidth = 3,
        );
    }

    if (activity.cooking) {
      // The cook at the stove, and Scouts waiting with plates.
      _at(canvas, const Offset(-108, 0), 1, () {
        _person(
          canvas,
          1,
          pose: _Pose.cook,
          hat: activity == CampActivity.dinner,
        );
      });
      _at(canvas, const Offset(40, 2), 1, () {
        _person(canvas, 4, pose: _Pose.plate, facingRight: false);
      });
      _at(canvas, const Offset(66, 4), 1, () {
        _person(canvas, 2, pose: _Pose.plate, facingRight: false, hat: true);
      });
    }
  }

  void _plate(Canvas canvas, double x) {
    canvas.drawOval(
      Rect.fromCenter(center: Offset(x, -52), width: 30, height: 5),
      Paint()..color = Colors.white,
    );
  }

  // ---------------------------------------------------------------- fire

  /// The fire ring with log benches. At the bonfire, Scouts sit around it
  /// roasting marshmallows.
  void _firePit(Canvas canvas, _Scene s) {
    _shadow(canvas, 300);
    final bench = Paint()..color = _log;
    final end = Paint()..color = const Color(0xFFD9B98A);
    for (final x in const [-150.0, 92.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, -14, 58, 14),
          const Radius.circular(7),
        ),
        bench,
      );
      canvas.drawOval(Rect.fromLTWH(x + 50, -14, 9, 14), end);
    }

    final bonfire = s.activity == CampActivity.bonfire;
    final cooled = s.activity == CampActivity.night;
    // Logs: a tall teepee for the bonfire, a burnt-down pile otherwise.
    final logPaint = Paint()
      ..color = cooled ? const Color(0xFF3A2A20) : _log
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    if (bonfire) {
      for (final (x0, x1) in const [
        (-30.0, 6.0),
        (30.0, -6.0),
        (-14.0, 4.0),
        (16.0, -2.0),
      ]) {
        canvas.drawLine(Offset(x0, -4), Offset(x1, -56), logPaint);
      }
    } else {
      canvas.drawLine(const Offset(-26, -6), const Offset(22, -12), logPaint);
      canvas.drawLine(const Offset(-20, -14), const Offset(26, -4), logPaint);
    }

    final stone = Paint()..color = _stone;
    final shade = Paint()..color = const Color(0xFF6C6C68);
    for (var i = 0; i < 14; i++) {
      final a = i / 14 * math.pi * 2;
      final front = math.sin(a) > 0;
      final center = Offset(math.cos(a) * 52, math.sin(a) * 10 - 4);
      if (front) continue;
      canvas.drawOval(
        Rect.fromCenter(center: center, width: 16, height: 10),
        stone,
      );
    }
    for (var i = 0; i < 14; i++) {
      final a = i / 14 * math.pi * 2;
      if (math.sin(a) <= 0) continue;
      final center = Offset(math.cos(a) * 52, math.sin(a) * 10 - 4);
      canvas.drawOval(
        Rect.fromCenter(center: center, width: 18, height: 12),
        stone,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: center + const Offset(0, 3),
          width: 14,
          height: 4,
        ),
        shade,
      );
    }

    if (bonfire) {
      // Scouts on the benches, sticks out toward the fire.
      for (final (x, look, sticks, hat) in const [
        (-138.0, 0, 63.0, false),
        (-104.0, 3, 40.0, true),
      ]) {
        _at(canvas, Offset(x, -14), 1, () {
          _person(canvas, look, pose: _Pose.roast, stick: sticks, hat: hat);
        });
      }
      for (final (x, look, sticks, hat) in const [
        (106.0, 1, 40.0, false),
        (140.0, 2, 63.0, true),
      ]) {
        _at(canvas, Offset(x, -14), 1, () {
          _person(
            canvas,
            look,
            pose: _Pose.roast,
            stick: sticks,
            facingRight: false,
            hat: hat,
          );
        });
      }
    }
  }

  // ---------------------------------------------------------------- lights

  /// Everything that gives off light, drawn after the land is darkened.
  void _lights(Canvas canvas, _Scene s) {
    final fire = s.firePit;
    final k = s.k;
    switch (s.activity) {
      case CampActivity.bonfire:
        final flicker = 0.9 + 0.1 * math.sin(s.t * 9) * math.sin(s.t * 5.3);
        _glow(
          canvas,
          fire + Offset(0, -40 * k),
          300 * k * flicker,
          const Color(0xFFFF9A3C),
          0.42,
        );
        _at(canvas, fire + Offset(0, -6 * k), k, () {
          _flames(canvas, s.t, 62, 1.3);
          _sparks(canvas, s.t);
        });
        _flashlightBeam(canvas, s);
      case CampActivity.night:
        final pulse = 0.7 + 0.3 * math.sin(s.t * 1.3);
        _glow(
          canvas,
          fire + Offset(0, -8 * k),
          70 * k,
          const Color(0xFFFF5A1F),
          0.35 * pulse,
        );
        _at(canvas, fire, k, () {
          final ember = Paint();
          for (var i = 0; i < 7; i++) {
            ember.color = Color.lerp(
              const Color(0xFFFF3D00),
              const Color(0xFFFFB13D),
              0.5 + 0.5 * math.sin(s.t * 2 + i * 1.7),
            )!.withValues(alpha: 0.85);
            canvas.drawCircle(
              Offset(-20 + i * 6.5, -8 - (i % 3) * 3.0),
              2.4,
              ember,
            );
          }
          _smoke(canvas, s.t, const Offset(0, -16), 0.25, 70);
        });
        _tentLights(canvas, s);
      default:
        break;
    }

    if (s.activity.cooking) {
      _at(canvas, s.kitchen, k, () {
        // The stove's burner and rising steam.
        final blue = Paint()..color = const Color(0xCC4FA3FF);
        for (var i = 0; i < 3; i++) {
          final x = -72.0 + i * 12;
          final h = 4 + 1.5 * math.sin(s.t * 12 + i);
          canvas.drawPath(
            Path()
              ..moveTo(x - 3, -64)
              ..lineTo(x, -64 - h)
              ..lineTo(x + 3, -64)
              ..close(),
            blue,
          );
        }
        final top = s.activity == CampActivity.dinner ? -92.0 : -74.0;
        _smoke(canvas, s.t, Offset(-60, top), 0.55, 90);
      });
    }
    _occasionLights(canvas, s);
  }

  /// Lanterns in every tent at 10 PM, going out one by one until the last
  /// is out at midnight.
  void _tentLights(Canvas canvas, _Scene s) {
    final tents = s.tents;
    for (var i = 0; i < tents.length; i++) {
      if (!CampsiteClock.tentLit(s.hour, i)) continue;
      final tent = tents[i];
      final flicker = 0.92 + 0.08 * math.sin(s.t * 7 + i * 2);
      final wall = tent.fly == null;
      final center = tent.at + Offset(0, (wall ? -50 : -18) * tent.k);
      _glow(
        canvas,
        center,
        (wall ? 110 : 80) * tent.k,
        const Color(0xFFFFD27A),
        0.38 * flicker,
      );
      _at(canvas, tent.at, tent.k, () {
        final light = Paint()
          ..color = const Color(0xFFFFD98A).withValues(alpha: 0.9 * flicker);
        canvas.drawPath(
          wall
              ? (Path()
                  ..moveTo(-22, -14)
                  ..lineTo(-14, -84)
                  ..lineTo(14, -84)
                  ..lineTo(22, -14)
                  ..close())
              : (Path()
                  ..moveTo(-24, 0)
                  ..cubicTo(-24, -44, 24, -44, 24, 0)
                  ..close()),
          light,
        );
      });
    }
  }

  /// The leader's flashlight, pointed at the ground ahead of them.
  void _flashlightBeam(Canvas canvas, _Scene s) {
    final (at, out, _) = _leaderAt(s);
    final size = s.k * 0.9 * _personScale * _adultScale;
    final dir = out ? 1.0 : -1.0;
    final hand = at + Offset(dir * 23 * size, -33 * size);
    final spot = at + Offset(dir * 62 * size, 2 * size);
    canvas.drawPath(
      Path()
        ..moveTo(hand.dx, hand.dy)
        ..lineTo(spot.dx - 16 * size, spot.dy)
        ..lineTo(spot.dx + 16 * size, spot.dy)
        ..close(),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x88FFF2C2), Color(0x22FFF2C2)],
        ).createShader(Rect.fromPoints(hand, spot)),
    );
    canvas.drawOval(
      Rect.fromCenter(center: spot, width: 36 * size, height: 9 * size),
      Paint()..color = const Color(0x55FFF2C2),
    );
  }

  void _glow(
    Canvas canvas,
    Offset center,
    double radius,
    Color color,
    double alpha,
  ) {
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.4),
            color.withValues(alpha: 0),
          ],
          stops: const [0, 0.4, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
  }

  void _flames(Canvas canvas, double t, double width, double tall) {
    for (final (color, scale) in const [
      (_flameRed, 1.0),
      (_flameOrange, 0.74),
      (_flameYellow, 0.45),
    ]) {
      final paint = Paint()..color = color;
      for (var i = 0; i < 3; i++) {
        final x = (i - 1) * width * 0.28 * scale;
        final w = width * 0.55 * scale;
        final h =
            width *
            tall *
            scale *
            (i == 1 ? 1.25 : 0.85) *
            (0.82 + 0.18 * math.sin(t * 7 + i * 2.1 + scale * 5));
        final sway = math.sin(t * 4.3 + i * 1.3) * w * 0.25;
        canvas.drawPath(
          Path()
            ..moveTo(x - w / 2, 0)
            ..quadraticBezierTo(x - w / 2, -h * 0.55, x + sway, -h)
            ..quadraticBezierTo(x + w / 2, -h * 0.55, x + w / 2, 0)
            ..close(),
          paint,
        );
      }
    }
  }

  void _sparks(Canvas canvas, double t) {
    final paint = Paint();
    const count = 14;
    for (var i = 0; i < count; i++) {
      final p = (t * 0.45 + i / count) % 1;
      paint.color = const Color(0xFFFFC14D).withValues(alpha: 1 - p);
      canvas.drawCircle(
        Offset(math.sin(i * 12.9 + p * 6) * 22 * (0.4 + p), -60 - p * 150),
        1.8 * (1 - p * 0.5),
        paint,
      );
    }
  }

  void _smoke(Canvas canvas, double t, Offset from, double alpha, double rise) {
    final paint = Paint();
    const count = 6;
    for (var i = 0; i < count; i++) {
      final p = (t * 0.3 + i / count) % 1;
      paint.color = Colors.white.withValues(
        alpha: alpha * (1 - p) * (p * 4).clamp(0.0, 1.0),
      );
      canvas.drawCircle(
        from + Offset(math.sin(p * 5 + i) * 10, -p * rise),
        5 + p * 14,
        paint,
      );
    }
  }

  // ---------------------------------------------------------------- people

  /// A Scout walking back and forth around [x].
  void _walker(
    Canvas canvas,
    _Scene s,
    double x,
    double y,
    double k,
    int look, {
    double range = 70,
    bool yawning = false,
    bool hat = false,
  }) {
    final (at, outward, stride) = _pace(
      s.t,
      x - range * s.k,
      x + range * s.k,
      s.k * (yawning ? 22 : 30),
      k,
    );
    // Every few seconds a big yawn: hand up to the mouth, mouth wide open.
    final yawn = yawning
        ? math.max(0.0, math.sin((s.t % 6) / 2.2 * math.pi)) *
              ((s.t % 6) < 2.2 ? 1 : 0)
        : 0.0;
    _at(canvas, Offset(at, y), k, () {
      _person(
        canvas,
        look,
        pose: _Pose.stand,
        walk: stride,
        facingRight: outward,
        hat: hat,
        mouth: yawn,
        arms: yawn > 0.15 ? (0.4 + 2.3 * yawn, 0.3) : null,
      );
    });
  }

  /// Someone pacing from [from] to [to] and back at [speed] pixels a
  /// second, drawn at size [k]. Gives where they are, whether they're on
  /// the way out, and their stride for [_person], matched to the distance
  /// covered so their feet don't slide.
  (double, bool, double) _pace(
    double t,
    double from,
    double to,
    double speed,
    double k,
  ) {
    final length = (to - from).abs();
    final distance = t * speed;
    final along = distance % (2 * length);
    final outward = along < length;
    final step = outward ? along : 2 * length - along;
    final x = from + (to > from ? step : -step);
    // One full stride (two steps) covers about 42 units of the drawing.
    final strideLength = _strideUnits * _personScale * k;
    return (x, outward, distance / strideLength * 2 * math.pi);
  }

  static const double _personScale = 1.2;
  static const double _adultScale = 1.12;
  static const double _legLength = 26;
  static const double _legSwing = 0.42;
  static final double _strideUnits = 4 * _legLength * math.sin(_legSwing);

  /// Two Scouts tossing a frisbee: a wind-up and throw, the catcher
  /// running to where it's going and reaching (sometimes jumping) for it.
  void _frisbee(
    Canvas canvas,
    _Scene s,
    double x0,
    double x1,
    double y,
    double k,
  ) {
    const flight = 1.6;
    final n = (s.t / flight).floor();
    final f = s.t / flight - n;
    final strideLength = _strideUnits * _personScale * k;
    double spot(int i, bool left) =>
        (left ? x0 : x1) + math.sin(i * 12.9898) * 26 * s.k;
    double ease(double v) {
      final c = v.clamp(0.0, 1.0);
      return c * c * (3 - 2 * c);
    }

    // Throws alternate: even ones go left to right.
    final leftThrows = n.isEven;
    final move = ease((f - 0.05) / 0.65);
    final catcherFrom = spot(n - 2, !leftThrows);
    final catcherTo = spot(n, !leftThrows);
    final catcherX = catcherFrom + (catcherTo - catcherFrom) * move;
    final throwerX = spot(n - 1, leftThrows);
    final jumps = n % 3 == 0;
    final jump = jumps && f > 0.7
        ? math.sin(math.pi * (f - 0.7) / 0.3) * 16 * s.k
        : 0.0;

    // The thrower winds back, flings it forward and follows through.
    final throwArm = f < 0.12
        ? -1.0 + f / 0.12 * 2.7
        : 1.7 - ease((f - 0.12) / 0.3) * 1.5;
    final reach = f > 0.55 ? ease((f - 0.55) / 0.3) : 0.0;
    final catchArms = (0.2 + reach * 2.4, 0.2 + reach * 2.0);
    final dist = (catcherTo - catcherFrom).abs() * move;

    void draw(bool left, double x, double dy, bool throwing) {
      _at(canvas, Offset(x, y - dy), k, () {
        _person(
          canvas,
          left ? 0 : 3,
          pose: _Pose.stand,
          facingRight: left,
          hat: !left,
          arms: throwing ? (throwArm, 0.4) : catchArms,
          walk: !throwing && move > 0 && move < 1 && dy == 0
              ? dist / strideLength * 2 * math.pi
              : null,
        );
      });
    }

    draw(
      true,
      leftThrows ? throwerX : catcherX,
      leftThrows ? 0 : jump,
      leftThrows,
    );
    draw(
      false,
      leftThrows ? catcherX : throwerX,
      leftThrows ? jump : 0,
      !leftThrows,
    );

    // The frisbee flies from hand to hand in an arc, wobbling and spinning.
    final dir = leftThrows ? 1.0 : -1.0;
    final from = Offset(throwerX + dir * 20 * k, y - 48 * k);
    final to = Offset(catcherTo - dir * 18 * k, y - 62 * k - jump);
    final p = ease(f * 1.05);
    final at =
        Offset.lerp(from, to, p)! +
        Offset(
          0,
          -math.sin(math.pi * p) * 46 * k + math.sin(f * math.pi * 6) * 2 * k,
        );
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(math.sin(s.t * 3) * 0.25 - dir * 0.15);
    final squash = 0.75 + 0.25 * math.sin(s.t * 28);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: 18 * k,
        height: 6 * k * squash,
      ),
      Paint()..color = const Color(0xFFFFCC00),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: 10 * k,
        height: 3 * k * squash,
      ),
      Paint()
        ..color = const Color(0xFFE0A800)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2 * k,
    );
    canvas.restore();
  }

  /// A Scout in a tan shirt, green pants and red neckerchief. The origin is
  /// at their feet, or their seat when sitting.
  void _person(
    Canvas canvas,
    int look, {
    required _Pose pose,
    bool facingRight = true,
    bool hat = false,
    double? walk,
    double stick = 60,
    (double, double)? arms,
    double mouth = 0,
    double nod = 0,
    bool logs = false,
    bool book = false,
    bool adult = false,
    bool foldedFlag = false,
    bool flashlight = false,
  }) {
    final skin = Paint()..color = _skins[look % _skins.length];
    final hair = Paint()..color = _hair[look % _hair.length];
    final shirt = Paint()..color = _shirt;
    final pants = Paint()..color = _pants;
    final limb = Paint()
      ..color = _shirt
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final leg = Paint()
      ..color = _pants
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;

    canvas.save();
    if (!facingRight) canvas.scale(-1, 1);
    canvas.scale(_personScale);
    if (adult) canvas.scale(_adultScale);

    final sitting = pose == _Pose.roast || pose == _Pose.sit;
    // Walking: the legs swing from the hip in turn, the body dips as the
    // legs spread, and each foot lifts as it swings forward.
    final angle = walk == null ? 0.0 : math.sin(walk) * _legSwing;
    final lift = walk == null ? 0.0 : math.cos(walk) * 3;
    final hip = sitting ? 0.0 : -_legLength * math.cos(angle);
    if (sitting) {
      canvas.drawLine(const Offset(0, 0), const Offset(14, 0), leg);
      canvas.drawLine(const Offset(14, 0), const Offset(16, 14), leg);
    } else {
      final shoe = Paint()..color = const Color(0xFF3A2A20);
      final farLeg = Paint()
        ..color = Color.lerp(_pants, Colors.black, 0.25)!
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round;
      for (final (paint, a, up) in [
        (farLeg, -angle, math.max(0.0, -lift)),
        (leg, angle, math.max(0.0, lift)),
      ]) {
        final foot = Offset(
          _legLength * math.sin(a),
          hip + _legLength * math.cos(a) - 2 - up,
        );
        canvas.drawLine(Offset(0, hip), foot, paint);
        canvas.drawCircle(foot + const Offset(1.5, 1), 3.2, shoe);
      }
      canvas.drawRect(Rect.fromLTRB(-7, hip - 2, 7, hip + 4), pants);
    }

    // The far arm, behind the body: posed, or swinging opposite the near
    // one when walking.
    final shoulderAt = Offset(2, hip - 20);
    final farArm = Paint()
      ..color = Color.lerp(_shirt, Colors.black, 0.2)!
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    if (arms != null && (pose == _Pose.stand || pose == _Pose.sit)) {
      canvas.drawLine(shoulderAt, _hand(shoulderAt, arms.$2), farArm);
    } else if (walk != null && pose == _Pose.stand) {
      canvas.drawLine(
        shoulderAt,
        shoulderAt + Offset(math.sin(angle * 1.2) * 18, math.cos(angle) * 18),
        farArm,
      );
    }

    final top = hip - 26;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(-8, top, 8, hip + 2),
        const Radius.circular(5),
      ),
      shirt,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-6, top + 1)
        ..lineTo(6, top + 1)
        ..lineTo(1, top + 11)
        ..close(),
      Paint()..color = _neckerchief,
    );

    final shoulder = Offset(2, top + 6);
    switch (pose) {
      case _Pose.stand:
        final hand = arms != null
            ? _hand(shoulder, arms.$1)
            : shoulder +
                  Offset(-math.sin(angle * 1.2) * 18, math.cos(angle) * 18);
        canvas.drawLine(shoulder, hand, limb);
        if (logs) _logsAt(canvas, hand);
        if (flashlight) {
          canvas.drawLine(
            hand,
            hand + const Offset(7, 3),
            Paint()
              ..color = const Color(0xFF2B2E31)
              ..strokeWidth = 4,
          );
        }
        if (foldedFlag) {
          // Folded into a triangle, stars showing.
          canvas.drawPath(
            Path()
              ..moveTo(hand.dx - 2, hand.dy - 2)
              ..lineTo(hand.dx + 14, hand.dy - 2)
              ..lineTo(hand.dx + 6, hand.dy - 11)
              ..close(),
            Paint()..color = const Color(0xFF3C3B6E),
          );
          final star = Paint()..color = Colors.white;
          canvas.drawCircle(hand + const Offset(4, -5), 0.9, star);
          canvas.drawCircle(hand + const Offset(8, -5), 0.9, star);
          canvas.drawCircle(hand + const Offset(6, -8), 0.9, star);
        }
      case _Pose.sit:
        if (book) {
          // An open handbook on the lap.
          canvas.drawLine(shoulder, Offset(13, top + 19), limb);
          final cover = Paint()..color = const Color(0xFF2F5D36);
          canvas.drawPath(
            Path()
              ..moveTo(6, top + 22)
              ..lineTo(14, top + 14)
              ..lineTo(24, top + 16)
              ..lineTo(16, top + 24)
              ..close(),
            cover,
          );
          final page = Paint()..color = Colors.white;
          canvas.drawPath(
            Path()
              ..moveTo(8, top + 21)
              ..lineTo(14, top + 15.5)
              ..lineTo(15, top + 21)
              ..close(),
            page,
          );
          canvas.drawPath(
            Path()
              ..moveTo(15, top + 21)
              ..lineTo(14, top + 15.5)
              ..lineTo(22, top + 17)
              ..close(),
            page,
          );
        } else {
          canvas.drawLine(
            shoulder,
            arms != null ? _hand(shoulder, arms.$1) : Offset(12, top + 20),
            limb,
          );
        }
      case _Pose.stretch:
        canvas.drawLine(Offset(-3, top + 5), Offset(-9, top - 20), limb);
        canvas.drawLine(Offset(3, top + 5), Offset(9, top - 20), limb);
      case _Pose.cook:
        // Holding a spatula over the stove.
        canvas.drawLine(shoulder, Offset(18, top + 12), limb);
        canvas.drawLine(
          Offset(18, top + 12),
          Offset(32, top + 4),
          Paint()
            ..color = const Color(0xFF555B61)
            ..strokeWidth = 2,
        );
      case _Pose.plate:
        canvas.drawLine(shoulder, Offset(14, top + 16), limb);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(18, top + 15), width: 16, height: 4),
          Paint()..color = Colors.white,
        );
      case _Pose.carry:
        canvas.drawLine(shoulder, Offset(12, top + 14), limb);
        final wood = Paint()
          ..color = _log
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(4, top + 12), Offset(20, top + 10), wood);
        canvas.drawLine(Offset(4, top + 17), Offset(20, top + 16), wood);
      case _Pose.roast:
        final hand = Offset(14, top + 14);
        canvas.drawLine(shoulder, hand, limb);
        final tip = hand + Offset(stick, -stick * 0.18);
        canvas.drawLine(
          hand,
          tip,
          Paint()
            ..color = const Color(0xFF8A6A42)
            ..strokeWidth = 1.6,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: tip, width: 7, height: 6),
            const Radius.circular(2),
          ),
          Paint()..color = const Color(0xFFF6E7C8),
        );
    }

    final head = Offset(1, top - 9 + nod);
    canvas.drawCircle(head, 8, skin);
    canvas.drawArc(
      Rect.fromCircle(center: head, radius: 8.4),
      math.pi * 1.05,
      math.pi * 0.95,
      true,
      hair,
    );
    if (adult) {
      // A beard and a campaign hat.
      canvas.drawArc(
        Rect.fromCircle(center: head + const Offset(0.5, 0.5), radius: 8.2),
        math.pi * 0.05,
        math.pi * 0.75,
        true,
        hair,
      );
      final felt = Paint()..color = const Color(0xFF9C7A4E);
      canvas.drawOval(
        Rect.fromCenter(
          center: head + const Offset(0, -6),
          width: 28,
          height: 5,
        ),
        felt,
      );
      canvas.drawPath(
        Path()
          ..moveTo(head.dx - 7, head.dy - 6)
          ..lineTo(head.dx - 4, head.dy - 16)
          ..lineTo(head.dx, head.dy - 13.5)
          ..lineTo(head.dx + 4, head.dy - 16)
          ..lineTo(head.dx + 7, head.dy - 6)
          ..close(),
        felt,
      );
      canvas.drawRect(
        Rect.fromLTRB(head.dx - 7, head.dy - 8.5, head.dx + 7, head.dy - 6.5),
        Paint()..color = const Color(0xFF4A3A28),
      );
    } else if (hat) {
      final cap = Paint()..color = _pants;
      canvas.drawArc(
        Rect.fromCircle(center: head + const Offset(0, -1), radius: 8.6),
        math.pi,
        math.pi,
        true,
        cap,
      );
      canvas.drawRect(
        Rect.fromLTRB(head.dx, head.dy - 2, head.dx + 13, head.dy + 0.5),
        cap,
      );
    }
    canvas.drawCircle(
      head + const Offset(4, 0),
      1.1,
      Paint()..color = const Color(0xFF1E2023),
    );
    if (mouth > 0.05) {
      canvas.drawOval(
        Rect.fromCenter(
          center: head + const Offset(5, 3.6),
          width: 3.4,
          height: 0.8 + 3.6 * mouth,
        ),
        Paint()..color = const Color(0xFF5A2A22),
      );
    }
    canvas.restore();
  }

  /// Where a hand ends up for an arm at [angle] from straight down
  /// (positive is forward, pi is straight up).
  Offset _hand(Offset shoulder, double angle) =>
      shoulder + Offset(math.sin(angle) * 18, math.cos(angle) * 18);

  void _logsAt(Canvas canvas, Offset hand) {
    final wood = Paint()
      ..color = _log
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      hand + const Offset(-8, -2),
      hand + const Offset(8, -3),
      wood,
    );
    canvas.drawLine(
      hand + const Offset(-8, 3),
      hand + const Offset(8, 2),
      wood,
    );
  }

  @override
  bool shouldRepaint(CampsitePainter oldDelegate) => true;
}

enum _Pose { stand, stretch, cook, plate, carry, roast, sit }

/// Where everything goes for one size of screen. Phones get their own
/// layout, with the camp spread over more rows so nothing overlaps.
class _Scene {
  _Scene(this.size, double hour, this.t, this.season, this.occasion)
    : hour = hour % 24,
      activity = occasion == CampOccasion.noMeeting
          ? CampActivity.quiet
          : CampsiteClock.activityAt(hour),
      k = math.min(size.width / 1300, size.height / 760).clamp(0.5, 1.5);

  final Size size;
  final double hour;
  final double t;
  final CampSeason season;
  final CampOccasion occasion;
  final CampActivity activity;

  /// How big things are drawn.
  final double k;

  double get w => size.width;
  double get h => size.height;

  /// Phones and other narrow screens.
  bool get narrow => w < 600;

  double get horizon => h * (narrow ? 0.40 : 0.58);
  double get back => narrow ? h * 0.48 : horizon + h * 0.08;
  double get front => math.min(h * (narrow ? 0.93 : 0.92), h - 16 * k);
  double get middle => narrow ? h * 0.62 : (back + front) / 2;

  /// Phones only: a row between the middle and the front.
  double get between => h * 0.77;

  Offset get trailer =>
      narrow ? Offset(w * 0.2, between) : Offset(w * 0.08, front - 6 * k);
  Offset get kitchen => Offset(w * (narrow ? 0.3 : 0.27), front);
  Offset get firePit => Offset(w * (narrow ? 0.76 : 0.75), front - 4 * k);

  /// On phones the wood pile is above and to the left of the fire.
  Offset get woodPile => narrow
      ? Offset(w * 0.62, between)
      : Offset(w * 0.75 + 205 * k, front - 14 * k);

  Offset get flagpole =>
      narrow ? Offset(w * 0.5, middle) : Offset(w * 0.655, back - 2 * k);

  /// The dirt clearing in the middle of camp.
  Rect get clearing => narrow
      ? Rect.fromCenter(
          center: Offset(w * 0.5, (between + front) / 2 + 10 * k),
          width: w * 1.3,
          height: (front - between) * 2.4,
        )
      : Rect.fromCenter(
          center: Offset(w * 0.5, front + 4 * k),
          width: w * 1.05,
          height: (front - middle) * 1.6,
        );

  /// The five tents: two wall tents, two dome tents and one more wall tent.
  List<_Tent> get tents => [
    _Tent(Offset(w * (narrow ? 0.11 : 0.13), back), k * 0.78),
    _Tent(Offset(w * (narrow ? 0.31 : 0.30), back), k * 0.78),
    _Tent(
      Offset(w * (narrow ? 0.52 : 0.725), back + 6 * k),
      k * 0.8,
      const Color(0xFFE5732E),
    ),
    _Tent(
      Offset(w * (narrow ? 0.69 : 0.835), back + 4 * k),
      k * 0.72,
      const Color(0xFF2F6FB5),
    ),
    _Tent(Offset(w * (narrow ? 0.89 : 0.92), back), k * 0.74),
  ];

  /// Extra tents in the field behind camp on a campout weekend.
  List<_Tent> get campoutTents {
    final y = horizon + (back - horizon) * (narrow ? 0.5 : 0.55);
    const colors = [
      Color(0xFFE8B43A),
      Color(0xFF3F8A4F),
      Color(0xFFC9442B),
      Color(0xFF6A4FA0),
      Color(0xFF2F9A9A),
    ];
    final spots = narrow ? _campoutSpotsNarrow : _campoutSpotsWide;
    return [
      for (var i = 0; i < spots.length; i++)
        _Tent(Offset(w * spots[i], y), k * 0.5, colors[i]),
    ];
  }

  // Campout tents go in the gaps between the camp's own tents, so they can
  // be seen, and clear of the big pines at the edges. A leafy tree in one of
  // these gaps steps aside (see [leafyTrees]).
  static const _campoutSpotsWide = [0.215, 0.64, 0.78];
  static const _campoutSpotsNarrow = [0.21, 0.43, 0.61, 0.78];

  /// Leafy trees along the far hills. On a campout, any tree that would
  /// touch a tent is left out, so no tent is ever in a tree.
  List<Offset> get leafyTrees {
    final y = horizon + (narrow ? 12 : 20) * k;
    final spots = narrow
        ? const [0.08, 0.4, 0.66, 0.94]
        : const [0.06, 0.19, 0.36, 0.47, 0.6, 0.79, 0.9];
    final tents = occasion == CampOccasion.campout
        ? [for (final tent in campoutTents) tent.at.dx]
        : const <double>[];
    return [
      for (final x in spots)
        if (tents.every((tent) => (tent - w * x).abs() > 60 * k))
          Offset(w * x, y),
    ];
  }

  // Where people do things in the middle of camp: a spot, and how far
  // either side of it they walk.
  (Offset, double) get leftWalk => narrow
      ? (Offset(w * 0.2, middle), 40)
      : (Offset(w * 0.21, back + 30 * k), 70);
  (Offset, double) get rightWalk => narrow
      ? (Offset(w * 0.75, h * 0.70), 40)
      : (Offset(w * 0.86, middle + 22 * k), 90);
  Offset get yawner => Offset(w * 0.8, middle + 8 * k);
  Offset get bench => Offset(w * (narrow ? 0.82 : 0.7), middle - 6 * k);

  /// Where the frisbee players stand. They move over when an event scene
  /// is on the right.
  (double, double) get frisbee => narrow
      ? (w * 0.64, w * (usesEventSpot ? 0.76 : 0.93))
      : (w * 0.66, w * (usesEventSpot ? 0.8 : 0.88));
  Offset get sign =>
      narrow ? Offset(w * 0.2, middle) : Offset(w * 0.21, back + 40 * k);

  /// The Court of Honor banner: left end, right end and height.
  (double, double, double) get banner => narrow
      ? (w * 0.06, w * 0.94, horizon - 10 * k)
      : (w * 0.63, w * 0.97, back - 118 * k);
}

/// A tent: where it stands, its size, and its rain fly color for a dome
/// tent (null for a wall tent).
class _Tent {
  const _Tent(this.at, this.k, [this.fly]);

  final Offset at;
  final double k;
  final Color? fly;
}
