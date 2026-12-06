part of 'campsite_painter.dart';

/// Where the extra scenes go.
extension _ExtraSpots on _Scene {
  /// The spot on the right of the middle row used by most event scenes.
  Offset get eventSpot => narrow
      ? Offset(w * 0.86, between - 6 * k)
      : Offset(w * 0.905, middle + 14 * k);

  /// True when today's scene puts something on [eventSpot].
  bool get usesEventSpot => const {
    CampOccasion.committee,
    CampOccasion.councilActivity,
    CampOccasion.elections,
    CampOccasion.advancement,
    CampOccasion.swim,
    CampOccasion.fundraiser,
    CampOccasion.hike,
  }.contains(occasion);

  /// Morning baseball on the left of camp: the batter, the pitcher and the
  /// ground they stand on.
  (double, double, double) get baseballSpot => narrow
      ? (w * 0.06, w * 0.36, middle)
      : (w * 0.03, w * 0.25, back + 46 * k);

  /// The torches around the fire ring on an OA day, from the fire pit.
  List<Offset> get torches => const [
    Offset(-172, -2),
    Offset(172, -2),
    Offset(-112, -40),
    Offset(112, -40),
    Offset(-40, -50),
    Offset(40, -50),
  ];

  /// The string of holiday lights: its posts and how low it sags between
  /// them.
  List<Offset> get lightPosts => [
    for (final x in const [-0.02, 0.2, 0.4, 0.6, 0.8, 1.02])
      Offset(w * x, back - 96 * k),
  ];
}

extension _Extras on CampsitePainter {
  static double _ease(double v) {
    final c = v.clamp(0.0, 1.0);
    return c * c * (3 - 2 * c);
  }

  // ------------------------------------------------------------ baseball

  /// Two Scouts playing baseball: the pitcher throws, the batter swings, and
  /// most of the time pops it back up for the pitcher to catch.
  void _baseball(Canvas canvas, _Scene s, double k) {
    final (batterX, pitcherX, y) = s.baseballSpot;
    const cycle = 2.8;
    final n = (s.t / cycle).floor();
    final f = s.t / cycle - n;
    final hit = n % 3 != 2;
    final scale = CampsitePainter._personScale * k;

    // Home plate, and the pitcher's spot.
    canvas.drawPath(
      Path()
        ..moveTo(batterX + 16 * k, y - 2 * k)
        ..lineTo(batterX + 26 * k, y - 2 * k)
        ..lineTo(batterX + 29 * k, y + 1 * k)
        ..lineTo(batterX + 21 * k, y + 3 * k)
        ..lineTo(batterX + 13 * k, y + 1 * k)
        ..close(),
      Paint()..color = Colors.white,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(pitcherX, y + 1 * k),
        width: 34 * k,
        height: 7 * k,
      ),
      Paint()..color = CampsitePainter._dirt,
    );

    // The pitcher winds up, throws, and on a pop fly reaches up to catch.
    final double throwArm;
    if (f < 0.18) {
      throwArm = -_ease(f / 0.18) * 1.3;
    } else if (f < 0.26) {
      throwArm = -1.3 + _ease((f - 0.18) / 0.08) * 3.0;
    } else {
      throwArm = 1.7 - _ease((f - 0.26) / 0.2) * 1.3;
    }
    final reach = hit ? _ease((f - 0.7) / 0.12) : 0.0;
    final pitcherArms = (
      throwArm + (2.9 - throwArm) * reach,
      0.5 + (2.7 - 0.5) * reach,
    );
    _at(canvas, Offset(pitcherX, y), k, () {
      _person(
        canvas,
        1,
        pose: _Pose.stand,
        facingRight: false,
        hat: true,
        arms: pitcherArms,
      );
    });

    // The batter: ready, swing through, hold, then back to ready.
    final swing = _ease((f - 0.42) / 0.1);
    final back = _ease((f - 0.86) / 0.12);
    final double hands;
    final double batAngle;
    final double batLength;
    if (swing < 0.5) {
      final p = swing / 0.5;
      hands = 3.6 + (1.45 - 3.6) * p;
      batAngle = 3.4 + (math.pi / 2 - 3.4) * p;
      batLength = 1;
    } else {
      // After contact the bat wraps around behind: seen from the side it
      // looks shorter, then points back.
      final p = (swing - 0.5) / 0.5;
      hands = 1.45 + (2.3 - 1.45) * p;
      final around = math.cos(p * math.pi);
      batAngle = around >= 0 ? math.pi / 2 : -math.pi / 2 + 0.5;
      batLength = around.abs();
    }
    final readyHands = hands + (3.6 - hands) * back;
    final readyAngle = batAngle + (3.4 - batAngle) * back;
    final readyLength = batLength + (1 - batLength) * back;
    _at(canvas, Offset(batterX, y), k, () {
      _person(
        canvas,
        3,
        pose: _Pose.stand,
        arms: (readyHands, readyHands - 0.15),
      );
      final hand =
          (const Offset(2, -46) +
              Offset(math.sin(readyHands) * 18, math.cos(readyHands) * 18)) *
          CampsitePainter._personScale;
      final dir = Offset(math.sin(readyAngle), math.cos(readyAngle));
      final tip = hand + dir * (36 * readyLength);
      final mid = hand + dir * (14 * readyLength);
      final wood = const Color(0xFFC68E4E);
      canvas.drawLine(
        hand - dir * 4,
        mid,
        Paint()
          ..color = wood
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        mid,
        tip,
        Paint()
          ..color = wood
          ..strokeWidth = 5.5
          ..strokeCap = StrokeCap.round,
      );
    });

    // The ball.
    final release = Offset(pitcherX - 24 * k, y - 58 * k);
    final contact = Offset(batterX + 40 * k, y - 52 * k);
    final catchAt = Offset(pitcherX - 8 * k, y - 78 * k);
    Offset? ball;
    if (f >= 0.26 && f < 0.47) {
      final p = (f - 0.26) / 0.21;
      ball =
          Offset.lerp(release, contact, p)! +
          Offset(0, -math.sin(math.pi * p) * 10 * k);
    } else if (f >= 0.47 && hit) {
      final p = ((f - 0.47) / 0.35).clamp(0.0, 1.0);
      ball =
          Offset.lerp(contact, catchAt, p)! +
          Offset(0, -math.sin(math.pi * p) * 150 * k);
    } else if (f >= 0.47 && f < 0.9) {
      // A miss goes past the batter and rolls to a stop.
      final p = _ease((f - 0.47) / 0.25);
      ball = Offset.lerp(contact, Offset(batterX - 34 * k, y - 3 * k), p);
    }
    if (ball != null) {
      canvas.drawCircle(ball, 2.8 * scale / 1.2, Paint()..color = Colors.white);
      canvas.drawCircle(
        ball,
        2.8 * scale / 1.2,
        Paint()
          ..color = const Color(0xFF9A9A9A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6 * k,
      );
    }
  }

  // ------------------------------------------------------- event scenes

  /// Things behind the tents: the lake on a swim day.
  void _occasionFar(Canvas canvas, _Scene s) {
    if (s.occasion != CampOccasion.swim) return;
    final k = s.k;
    final center = Offset(
      s.w * (s.narrow ? 0.74 : 0.86),
      s.horizon + (s.back - s.horizon) * 0.42,
    );
    final lake = Rect.fromCenter(
      center: center,
      width: s.w * (s.narrow ? 0.62 : 0.34),
      height: (s.back - s.horizon) * 0.42,
    );
    canvas.drawOval(
      lake.inflate(5 * k),
      Paint()..color = const Color(0xFFD9C79A),
    );
    canvas.drawOval(
      lake,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF4F9FD8), Color(0xFF2C78B8)],
        ).createShader(lake),
    );
    // Ripples drifting across.
    final ripple = Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..strokeWidth = 1.4 * k
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 6; i++) {
      final x = lake.left + lake.width * ((i * 0.17 + s.t * 0.015) % 0.8 + 0.1);
      final y = lake.top + lake.height * (0.3 + (i % 3) * 0.2);
      canvas.drawLine(Offset(x, y), Offset(x + 14 * k, y), ripple);
    }
    // A dock running out into the water.
    final dock = Paint()..color = CampsitePainter._woodDark;
    canvas.drawRect(
      Rect.fromLTWH(
        lake.left + lake.width * 0.2,
        lake.center.dy - 2 * k,
        lake.width * 0.24,
        5 * k,
      ),
      dock,
    );
  }

  /// Things among the tents: the holiday lights' string and posts, and the
  /// council banner.
  void _occasionBack(Canvas canvas, _Scene s) {
    final k = s.k;
    switch (s.occasion) {
      case CampOccasion.holiday:
        final posts = s.lightPosts;
        final pole = Paint()
          ..color = CampsitePainter._woodDark
          ..strokeWidth = 3 * k;
        for (final post in posts.sublist(1, posts.length - 1)) {
          canvas.drawLine(
            Offset(post.dx, s.back + 6 * k),
            post + Offset(0, -2 * k),
            pole,
          );
        }
        final wire = Paint()
          ..color = const Color(0xFF2E3A2A)
          ..strokeWidth = 1.2 * k
          ..style = PaintingStyle.stroke;
        final path = Path()..moveTo(posts.first.dx, posts.first.dy);
        for (var i = 1; i < posts.length; i++) {
          final a = posts[i - 1];
          final b = posts[i];
          path.quadraticBezierTo((a.dx + b.dx) / 2, a.dy + 44 * k, b.dx, b.dy);
        }
        canvas.drawPath(path, wire);
      case CampOccasion.councilActivity:
        _banner(
          canvas,
          s,
          text: 'COUNCIL ACTIVITY TODAY',
          board: const Color(0xFF6A1B9A),
        );
      default:
        break;
    }
  }

  /// The scene on the right of the middle row.
  void _occasionMiddle(Canvas canvas, _Scene s) {
    if (!s.usesEventSpot) return;
    final k = s.k * 0.9;
    _at(canvas, s.eventSpot, k, () {
      switch (s.occasion) {
        case CampOccasion.committee:
          _committee(canvas, s);
        case CampOccasion.councilActivity:
          _canopy(canvas);
        case CampOccasion.elections:
          _ballotBox(canvas);
        case CampOccasion.advancement:
          _boardOfReview(canvas);
        case CampOccasion.swim:
          _buddyBoard(canvas, s);
        case CampOccasion.fundraiser:
          _popcornStand(canvas);
        case CampOccasion.hike:
          _backpacks(canvas);
        default:
          break;
      }
    });
  }

  /// Things at the front: the torch poles and the service project's tools.
  void _occasionFront(Canvas canvas, _Scene s) {
    final k = s.k;
    switch (s.occasion) {
      case CampOccasion.oa:
        _at(canvas, s.firePit, k, () {
          for (final at in s.torches) {
            canvas.drawLine(
              at,
              at + const Offset(0, -50),
              Paint()
                ..color = const Color(0xFF5A3A20)
                ..strokeWidth = 4
                ..strokeCap = StrokeCap.round,
            );
            canvas.drawPath(
              Path()
                ..moveTo(at.dx - 6, at.dy - 58)
                ..lineTo(at.dx + 6, at.dy - 58)
                ..lineTo(at.dx + 3, at.dy - 48)
                ..lineTo(at.dx - 3, at.dy - 48)
                ..close(),
              Paint()..color = const Color(0xFF3A3A3A),
            );
          }
        });
      case CampOccasion.serviceProject:
        _at(
          canvas,
          s.trailer + Offset(-120 * k, 18 * k),
          k,
          () => _serviceTools(canvas),
        );
      default:
        break;
    }
  }

  /// Lights drawn over the dark: the torch flames and the holiday bulbs.
  void _occasionLights(Canvas canvas, _Scene s) {
    final k = s.k;
    final dark = CampsiteClock.darkness(s.hour);
    switch (s.occasion) {
      case CampOccasion.oa:
        for (var i = 0; i < s.torches.length; i++) {
          final at = s.firePit + (s.torches[i] + const Offset(0, -58)) * k;
          if (dark > 0) {
            _glow(
              canvas,
              at + Offset(0, -8 * k),
              60 * k,
              const Color(0xFFFF9A3C),
              0.4 * dark,
            );
          }
          _at(
            canvas,
            at,
            k * 0.55,
            () => _flames(canvas, s.t + i * 1.7, 20, 1.0),
          );
        }
      case CampOccasion.holiday:
        final posts = s.lightPosts;
        const colors = [
          Color(0xFFFF3B3B),
          Color(0xFF3BD15A),
          Color(0xFFFFD23B),
          Color(0xFF3B8BFF),
          Color(0xFFFFFFFF),
        ];
        var bulb = 0;
        for (var i = 1; i < posts.length; i++) {
          final a = posts[i - 1];
          final b = posts[i];
          final control = Offset((a.dx + b.dx) / 2, a.dy + 44 * k);
          final count = math.max(3, ((b.dx - a.dx) / (24 * k)).floor());
          for (var j = 1; j < count; j++) {
            final p = j / count;
            final at =
                a * ((1 - p) * (1 - p)) +
                control * (2 * p * (1 - p)) +
                b * (p * p);
            final color = colors[bulb % colors.length];
            final twinkle = 0.6 + 0.4 * math.sin(s.t * 2.2 + bulb * 1.9);
            if (dark > 0) {
              _glow(
                canvas,
                at + Offset(0, 4 * k),
                12 * k,
                color,
                0.55 * dark * twinkle,
              );
            }
            canvas.drawOval(
              Rect.fromCenter(
                center: at + Offset(0, 4 * k),
                width: 4.5 * k,
                height: 6.5 * k,
              ),
              Paint()
                ..color = Color.lerp(
                  color.withValues(alpha: 0.7),
                  color,
                  twinkle,
                )!,
            );
            bulb++;
          }
        }
      default:
        break;
    }
  }

  // --------------------------------------------------------------- props

  Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round;

  /// A folding chair seen from the side, its seat at [seat], its back on
  /// the left unless [backRight].
  void _chair(Canvas canvas, Offset seat, {bool backRight = false}) {
    final metal = _stroke(const Color(0xFF55585C), 2.4);
    final dir = backRight ? 1.0 : -1.0;
    canvas.drawLine(
      seat + Offset(-9 * dir, 0),
      seat + Offset(9 * dir, 0),
      _stroke(const Color(0xFF6B6F74), 3.5),
    );
    canvas.drawLine(
      seat + Offset(-8 * dir, 0),
      seat + Offset(8 * dir, -seat.dy),
      metal,
    );
    canvas.drawLine(
      seat + Offset(8 * dir, 0),
      seat + Offset(-8 * dir, -seat.dy),
      metal,
    );
    canvas.drawLine(
      seat + Offset(-9 * dir, 0),
      seat + Offset(-11 * dir, -26),
      _stroke(const Color(0xFF6B6F74), 3),
    );
  }

  /// A folding table, [half] wide each side, its top at [top].
  void _table(Canvas canvas, double half, double top, Color cloth) {
    final leg = _stroke(const Color(0xFF55585C), 2.4);
    canvas.drawLine(Offset(-half + 6, top), Offset(-half + 6, 0), leg);
    canvas.drawLine(Offset(half - 6, top), Offset(half - 6, 0), leg);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(-half, top - 3, half, top + 8),
        const Radius.circular(2),
      ),
      Paint()..color = cloth,
    );
  }

  void _papers(Canvas canvas, Offset at) {
    final paper = Paint()..color = Colors.white;
    final line = _stroke(const Color(0xFFB0B4BA), 0.8);
    for (var i = 0; i < 2; i++) {
      final r = Rect.fromLTWH(at.dx + i * 3, at.dy - 2 - i * 1.5, 12, 3);
      canvas.drawRect(r, paper);
      canvas.drawLine(
        r.centerLeft + const Offset(2, 0),
        r.centerRight - const Offset(2, 0),
        line,
      );
    }
  }

  void _mug(Canvas canvas, _Scene s, Offset at, Color color) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(at.dx - 3, at.dy - 8, 6, 8),
        const Radius.circular(1.5),
      ),
      Paint()..color = color,
    );
    canvas.drawArc(
      Rect.fromLTWH(at.dx + 1.5, at.dy - 7, 5, 5),
      -math.pi / 2,
      math.pi,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    // Steam.
    final steam = Paint()
      ..color = Colors.white.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final rise = (s.t * 0.8 + at.dx * 0.1) % 1.0;
    final path = Path()..moveTo(at.dx, at.dy - 10 - rise * 4);
    path.quadraticBezierTo(
      at.dx + 3,
      at.dy - 14 - rise * 4,
      at.dx,
      at.dy - 18 - rise * 4,
    );
    canvas.drawPath(path, steam);
  }

  /// Two committee members at a folding table, with papers and coffee.
  void _committee(Canvas canvas, _Scene s) {
    _shadow(canvas, 110);
    _chair(canvas, const Offset(-44, -22));
    _chair(canvas, const Offset(44, -22), backRight: true);
    _at(canvas, const Offset(-44, -22), 1, () {
      _person(canvas, 5, pose: _Pose.sit, adult: true, arms: (1.4, 1.2));
    });
    _at(canvas, const Offset(44, -22), 1, () {
      _person(
        canvas,
        2,
        pose: _Pose.sit,
        adult: true,
        facingRight: false,
        arms: (1.6, 1.3),
      );
    });
    _table(canvas, 26, -36, const Color(0xFFF2F2EE));
    _papers(canvas, const Offset(-14, -39));
    _mug(canvas, s, const Offset(14, -39), const Color(0xFF8A3B2E));
    _mug(canvas, s, const Offset(-20, -39), const Color(0xFF2F5D8A));
  }

  /// A pop-up canopy tent with a table of brochures under it.
  void _canopy(Canvas canvas) {
    _shadow(canvas, 130);
    final leg = _stroke(const Color(0xFF8E9399), 3);
    canvas.drawLine(const Offset(-56, 0), const Offset(-56, -82), leg);
    canvas.drawLine(const Offset(56, 0), const Offset(56, -82), leg);
    _table(canvas, 34, -30, const Color(0xFF6A1B9A));
    final brochure = Paint()..color = Colors.white;
    for (var i = 0; i < 4; i++) {
      canvas.drawRect(Rect.fromLTWH(-26.0 + i * 14, -40, 8, 7), brochure);
    }
    canvas.drawPath(
      Path()
        ..moveTo(-66, -82)
        ..lineTo(0, -108)
        ..lineTo(66, -82)
        ..close(),
      Paint()..color = const Color(0xFF6A1B9A),
    );
    // A scalloped edge in purple and white.
    for (var i = 0; i < 8; i++) {
      final x = -66.0 + i * 16.5;
      canvas.drawPath(
        Path()
          ..moveTo(x, -82)
          ..lineTo(x + 16.5, -82)
          ..quadraticBezierTo(x + 8.25, -70, x, -82)
          ..close(),
        Paint()..color = i.isEven ? const Color(0xFF6A1B9A) : Colors.white,
      );
    }
  }

  /// A ballot box on a little table and a Vote Today sign.
  void _ballotBox(Canvas canvas) {
    _shadow(canvas, 100);
    _table(canvas, 22, -30, const Color(0xFF003F87));
    final box = Rect.fromLTWH(-14, -58, 28, 25);
    canvas.drawRect(box, Paint()..color = Colors.white);
    canvas.drawRect(
      box,
      Paint()
        ..color = const Color(0xFF9AA0A6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.drawRect(
      Rect.fromLTWH(-8, -57, 16, 2.5),
      Paint()..color = const Color(0xFF2B2E31),
    );
    canvas.drawRect(
      Rect.fromLTWH(-14, -46, 28, 6),
      Paint()..color = const Color(0xFFCE1126),
    );
    // The sign on a post.
    canvas.drawLine(
      const Offset(44, 0),
      const Offset(44, -70),
      _stroke(CampsitePainter._woodDark, 4),
    );
    final sign = Rect.fromLTWH(20, -104, 48, 34);
    canvas.drawRRect(
      RRect.fromRectAndRadius(sign, const Radius.circular(3)),
      Paint()..color = const Color(0xFF003F87),
    );
    canvas.drawRect(
      Rect.fromLTWH(sign.left, sign.bottom - 6, sign.width, 6),
      Paint()..color = const Color(0xFFCE1126),
    );
    _text(canvas, 'VOTE', Rect.fromLTWH(22, -103, 44, 15), Colors.white);
    _text(canvas, 'TODAY', Rect.fromLTWH(22, -90, 44, 13), Colors.white);
  }

  /// A board of review: a table with three chairs behind it and one for
  /// the Scout in front.
  void _boardOfReview(Canvas canvas) {
    _shadow(canvas, 120);
    // The three chairs' backs show above the table.
    for (final x in const [-30.0, 0.0, 30.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - 9, -62, 18, 30),
          const Radius.circular(3),
        ),
        Paint()..color = const Color(0xFF6B6F74),
      );
    }
    _table(canvas, 46, -34, const Color(0xFF003F87));
    // A handbook and papers on the table.
    canvas.drawRect(
      const Rect.fromLTWH(-8, -41, 14, 4),
      Paint()..color = const Color(0xFF2F5D36),
    );
    _papers(canvas, const Offset(16, -37));
    // The Scout's chair, facing the board.
    _chair(canvas, const Offset(62, -22), backRight: true);
  }

  /// The swim buddy board: tags on hooks under In and Out.
  void _buddyBoard(Canvas canvas, _Scene s) {
    _shadow(canvas, 90);
    final post = _stroke(CampsitePainter._woodDark, 4);
    canvas.drawLine(const Offset(-30, 0), const Offset(-30, -56), post);
    canvas.drawLine(const Offset(30, 0), const Offset(30, -56), post);
    final board = Rect.fromLTWH(-40, -100, 80, 50);
    canvas.drawRRect(
      RRect.fromRectAndRadius(board, const Radius.circular(3)),
      Paint()..color = CampsitePainter._wood,
    );
    _text(canvas, 'BUDDY BOARD', Rect.fromLTWH(-38, -99, 76, 12), Colors.white);
    final hook = Paint()..color = const Color(0xFF3A2A20);
    for (var row = 0; row < 3; row++) {
      for (var col = 0; col < 6; col++) {
        final at = Offset(-33.0 + col * 13.2, -80.0 + row * 10);
        canvas.drawCircle(at, 1, hook);
        if ((row * 6 + col) % 4 != 3) {
          canvas.drawRect(
            Rect.fromLTWH(at.dx - 3, at.dy + 1, 6, 6),
            Paint()
              ..color = (row + col).isEven
                  ? const Color(0xFFCE1126)
                  : Colors.white,
          );
        }
      }
    }
    // A life ring hanging from the post.
    canvas.drawCircle(
      const Offset(30, -36),
      9,
      Paint()
        ..color = const Color(0xFFE8452C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5,
    );
  }

  /// A popcorn stand with a striped awning and tins on the counter.
  void _popcornStand(Canvas canvas) {
    _shadow(canvas, 110);
    final booth = Rect.fromLTWH(-44, -46, 88, 46);
    canvas.drawRect(booth, Paint()..color = const Color(0xFFF4EBD6));
    canvas.drawRect(
      Rect.fromLTWH(-48, -50, 96, 6),
      Paint()..color = CampsitePainter._woodDark,
    );
    _text(
      canvas,
      'POPCORN',
      Rect.fromLTWH(-40, -36, 80, 22),
      const Color(0xFFCE1126),
    );
    // Tins on the counter.
    for (final (x, color) in const [
      (-38.0, Color(0xFFCE1126)),
      (-26.0, Color(0xFF003F87)),
      (24.0, Color(0xFFE8B43A)),
      (36.0, Color(0xFFCE1126)),
    ]) {
      canvas.drawRect(
        Rect.fromLTWH(x - 5, -64, 10, 14),
        Paint()..color = color,
      );
      canvas.drawOval(
        Rect.fromLTWH(x - 5, -67, 10, 5),
        Paint()..color = const Color(0xFFFFF3C4),
      );
    }
    // Posts and the striped awning.
    final post = _stroke(CampsitePainter._woodDark, 3);
    canvas.drawLine(const Offset(-46, -50), const Offset(-46, -96), post);
    canvas.drawLine(const Offset(46, -50), const Offset(46, -96), post);
    for (var i = 0; i < 8; i++) {
      final x = -54.0 + i * 13.5;
      canvas.drawPath(
        Path()
          ..moveTo(x, -104)
          ..lineTo(x + 13.5, -104)
          ..lineTo(x + 13.5, -88)
          ..quadraticBezierTo(x + 6.75, -82, x, -88)
          ..close(),
        Paint()..color = i.isEven ? const Color(0xFFCE1126) : Colors.white,
      );
    }
  }

  /// Backpacks lined up with sleeping pads, and a trail sign.
  void _backpacks(Canvas canvas) {
    _shadow(canvas, 110);
    const packs = [
      Color(0xFF2F6FB5),
      Color(0xFFCE5A2E),
      Color(0xFF3E6B3A),
      Color(0xFF7A3E8E),
    ];
    for (var i = 0; i < packs.length; i++) {
      final x = -48.0 + i * 22;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - 8, -30, 16, 30),
          const Radius.circular(5),
        ),
        Paint()..color = packs[i],
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - 6, -14, 12, 9),
          const Radius.circular(2),
        ),
        Paint()..color = Color.lerp(packs[i], Colors.black, 0.25)!,
      );
      // A rolled sleeping pad on top.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - 9, -37, 18, 7),
          const Radius.circular(3.5),
        ),
        Paint()..color = const Color(0xFFE8B43A),
      );
    }
    // The trail sign, pointing out of camp.
    canvas.drawLine(
      const Offset(50, 0),
      const Offset(50, -66),
      _stroke(CampsitePainter._woodDark, 4),
    );
    canvas.drawPath(
      Path()
        ..moveTo(30, -80)
        ..lineTo(70, -80)
        ..lineTo(80, -70)
        ..lineTo(70, -60)
        ..lineTo(30, -60)
        ..close(),
      Paint()..color = CampsitePainter._wood,
    );
    _text(canvas, 'TRAIL', Rect.fromLTWH(32, -78, 38, 16), Colors.white);
  }

  /// Rakes and shovels leaning on the trailer, and full trash bags.
  void _serviceTools(Canvas canvas) {
    final handle = _stroke(const Color(0xFFB98A57), 3);
    final metal = _stroke(const Color(0xFF6B6F74), 2);
    // A rake.
    canvas.drawLine(const Offset(96, 0), const Offset(84, -78), handle);
    canvas.drawLine(const Offset(90, 2), const Offset(104, 0), metal);
    for (var i = 0; i < 5; i++) {
      canvas.drawLine(
        Offset(90.0 + i * 3.5, 1),
        Offset(90.0 + i * 3.5, 6),
        metal,
      );
    }
    // A shovel.
    canvas.drawLine(const Offset(108, -2), const Offset(96, -76), handle);
    canvas.drawPath(
      Path()
        ..moveTo(103, -4)
        ..lineTo(114, -6)
        ..lineTo(112, 8)
        ..quadraticBezierTo(108, 12, 105, 8)
        ..close(),
      Paint()..color = const Color(0xFF6B6F74),
    );
    // Three full trash bags, tied at the top.
    for (final x in const [126.0, 146.0, 136.0]) {
      final front = x == 136.0;
      final y = front ? 10.0 : 4.0;
      final bag = Paint()..color = const Color(0xFF2B2E31);
      canvas.drawOval(Rect.fromLTWH(x - 11, y - 22, 22, 24), bag);
      canvas.drawPath(
        Path()
          ..moveTo(x - 3, y - 20)
          ..lineTo(x - 5, y - 28)
          ..lineTo(x + 5, y - 28)
          ..lineTo(x + 3, y - 20)
          ..close(),
        bag,
      );
      canvas.drawLine(
        Offset(x - 6, y - 14),
        Offset(x - 2, y - 6),
        _stroke(Colors.white.withValues(alpha: 0.25), 1.5),
      );
    }
  }
}
