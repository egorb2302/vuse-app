part of 'app.dart';

const _autoAdvance = Duration(seconds: 6);
const _morphTime = Duration(milliseconds: 900);
const _maxTodayItems = 8;
const _todayShapes = [
  GlyphShape.cookie,
  GlyphShape.clover,
  GlyphShape.softSquare,
  GlyphShape.sunny,
];

class _TodayItem {
  const _TodayItem({
    required this.title,
    required this.caption,
    required this.action,
    required this.icon,
    required this.onPressed,
  });

  final String title;
  final String caption;
  final String action;
  final IconData icon;
  final VoidCallback onPressed;
}

class _TodayTab extends StatefulWidget {
  const _TodayTab({required this.home, required this.sessions});
  final _VuseHomeState home;
  final List<LearningSession> sessions;

  @override
  State<_TodayTab> createState() => _TodayTabState();
}

class _TodayTabState extends State<_TodayTab> with TickerProviderStateMixin {
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 28),
  );
  late final AnimationController _morph = AnimationController(
    vsync: this,
    duration: _morphTime,
    value: 1,
  );
  Timer? _timer;
  int _index = 0;
  int _count = 0;
  double Function(double) _fromRadius = (t) =>
      glyphRadius(GlyphShape.cookie, t);
  double Function(double) _toRadius = (t) => glyphRadius(GlyphShape.cookie, t);
  GlyphShape? _shownShape;
  String? _shownKey;

  bool get _still => !ambientMotion || MediaQuery.of(context).disableAnimations;

  bool get _paused =>
      _still ||
      MediaQuery.of(context).accessibleNavigation ||
      !TickerMode.valuesOf(context).enabled;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still) {
      _ambient.stop();
    } else if (!_ambient.isAnimating) {
      _ambient.repeat();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ambient.dispose();
    _morph.dispose();
    super.dispose();
  }

  void _schedule() {
    _timer?.cancel();
    if (_paused || _count < 2) return;
    _timer = Timer(_autoAdvance, () {
      if (mounted) _go(_index + 1);
    });
  }

  void _go(int index) {
    if (_count == 0) return;
    setState(() {
      _index = index % _count;
      _shownKey = null;
    });
  }

  void _shapeTo(GlyphShape shape) {
    if (_shownShape == shape) return;
    final first = _shownShape == null;
    _shownShape = shape;
    final to = _toRadius;
    final from = _morph.isCompleted ? to : _fromRadius;
    final at = Curves.easeInOutCubic.transform(_morph.value);
    _fromRadius = (t) {
      final a = from(t);
      return a + (to(t) - a) * at;
    };
    _toRadius = (t) => glyphRadius(shape, t);
    if (first || _still) {
      _fromRadius = _toRadius;
      _morph.value = 1;
    } else {
      _morph.forward(from: 0);
    }
  }

  List<_TodayItem> _items(BuildContext context) {
    final home = widget.home;
    final l10n = context.l10n;
    final now = DateTime.now();
    final sessions = widget.sessions;
    final topics = preparedTopicsFor(context.languageCode);
    final active = sessions.where((s) => s.isActive).toList();
    final hero = todayHero(sessions);
    final revisits = active.where((s) => s.reviewIsDue && !s.pinned).toList();
    final pinned = sessions
        .where((s) => s.pinned && !s.isArchived && s != hero)
        .toList();
    final others = active
        .where((s) => s != hero && !s.reviewIsDue && !s.pinned)
        .take(_todayMaterials)
        .toList();
    final started = {for (final session in sessions) session.title};
    final fresh = topics.where((t) => !started.contains(t.title)).toList();
    _TodayItem material(LearningSession session, String caption) => _TodayItem(
      title: session.title,
      caption: caption,
      action: l10n.continueAction,
      icon: Icons.arrow_forward,
      onPressed: () => home._open(session),
    );
    final items = <_TodayItem>[
      if (hero != null)
        material(
          hero,
          [
            _stateWords(context, hero),
            ?_revisitEnd(l10n, hero, now),
          ].join(' · '),
        ),
      for (final session in revisits)
        material(
          session,
          '${l10n.designTodayToRevisit} · ${_when(context, _explainedAt(session), now)}',
        ),
      for (final session in pinned)
        material(
          session,
          '${l10n.todayPinned} · ${_stateWords(context, session)}',
        ),
      for (final session in others)
        material(session, _stateWords(context, session)),
    ];
    final samples = sessions.isEmpty ? fresh : fresh.take(3);
    for (final topic in samples) {
      items.add(
        _TodayItem(
          title: topic.title,
          caption: topic.category,
          action: l10n.designFirstRunTry,
          icon: Icons.arrow_forward,
          onPressed: () => home._start(topic),
        ),
      );
    }
    return items.take(_maxTodayItems).toList();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final home = widget.home;
    final firstRun = widget.sessions.isEmpty;
    final items = _items(context);
    _count = items.length;
    final stays = _index < _count && items[_index].title == _shownKey;
    final kept = stays ? _index : items.indexWhere((i) => i.title == _shownKey);
    if (kept >= 0) {
      _index = kept;
    } else if (_index >= _count) {
      _index = 0;
    }
    final item = items.isEmpty ? null : items[_index];
    _shownKey = item?.title;
    _shapeTo(_todayShapes[_index % _todayShapes.length]);
    _schedule();
    final dark = VuseColors.current.brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: VuseColors.surface,
        body: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _AuroraPainter(_ambient, VuseColors.current),
                ),
              ),
            ),
            SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _TodayTop(
                    actions: [
                      if (!firstRun) home._searchButton(context),
                      home._settingsButton(context),
                    ],
                  ),
                  home._backupNotice(context),
                  Expanded(
                    child: item == null
                        ? _TodayEmpty(onAdd: home._addMaterial)
                        : _TodayStage(
                            item: item,
                            index: _index,
                            count: _count,
                            morph: _morph,
                            ambient: _ambient,
                            fromRadius: _fromRadius,
                            toRadius: _toRadius,
                            onNext: () => _go(_index + 1),
                            onPrevious: () => _go(_index - 1 + _count),
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item != null)
                          _TodayDots(
                            count: _count,
                            index: _index,
                            onSelect: _go,
                          ),
                        const SizedBox(height: 8),
                        if (item != null)
                          _TodayAction(
                            label: item.action,
                            icon: item.icon,
                            onPressed: item.onPressed,
                          ),
                        if (firstRun)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: TextButton(
                              onPressed: home._addMaterial,
                              style: TextButton.styleFrom(
                                foregroundColor: VuseColors.onSurfaceVariant,
                              ),
                              child: Text(l10n.designFirstRunPaste),
                            ),
                          )
                        else
                          const SizedBox(height: 16),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodayTop extends StatelessWidget {
  const _TodayTop({required this.actions});
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 64,
    child: Row(
      children: [
        const SizedBox(width: VuseSpace.edge - 4),
        Expanded(
          child: Semantics(
            header: true,
            label: 'vuse',
            child: ExcludeSemantics(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Row(
                  children: [
                    CustomPaint(
                      size: const Size.square(26),
                      painter: _BrandMarkPainter(VuseColors.onSurface),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'vuse',
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontFamily: VuseType.serif,
                        fontSize: 27,
                        height: 1,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.5,
                        color: VuseColors.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        ...actions,
        const SizedBox(width: 4),
      ],
    ),
  );
}

class _BrandMarkPainter extends CustomPainter {
  _BrandMarkPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      glyphPath(GlyphShape.cookie, Offset.zero & size),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_BrandMarkPainter old) => old.color != color;
}

class _TodayStage extends StatelessWidget {
  const _TodayStage({
    required this.item,
    required this.index,
    required this.count,
    required this.morph,
    required this.ambient,
    required this.fromRadius,
    required this.toRadius,
    required this.onNext,
    required this.onPrevious,
  });

  final _TodayItem item;
  final int index;
  final int count;
  final Animation<double> morph;
  final Animation<double> ambient;
  final double Function(double) fromRadius;
  final double Function(double) toRadius;
  final VoidCallback onNext;
  final VoidCallback onPrevious;

  @override
  Widget build(BuildContext context) {
    final dark = VuseColors.current.brightness == Brightness.dark;
    final body = dark ? VuseColors.lit : VuseColors.surfaceContainerLowest;
    final ink = dark ? VuseColors.onLit : VuseColors.onSurface;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(
          constraints.maxWidth - 40,
          constraints.maxHeight - 12,
        );
        final glyph = math.max(0.0, side);
        return Center(
          child: Semantics(
            button: true,
            label: '${item.title}. ${item.caption}',
            value: count > 1 ? '${index + 1} / $count' : null,
            increasedValue: count > 1
                ? '${(index + 1) % count + 1} / $count'
                : null,
            decreasedValue: count > 1
                ? '${(index - 1 + count) % count + 1} / $count'
                : null,
            hint: item.action,
            onTap: item.onPressed,
            onIncrease: count > 1 ? onNext : null,
            onDecrease: count > 1 ? onPrevious : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: item.onPressed,
              onHorizontalDragEnd: count < 2
                  ? null
                  : (details) {
                      final v = details.primaryVelocity ?? 0;
                      if (v < -150) onNext();
                      if (v > 150) onPrevious();
                    },
              child: SizedBox.square(
                dimension: glyph,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _MorphGlyphPainter(
                          morph: morph,
                          ambient: ambient,
                          fromRadius: fromRadius,
                          toRadius: toRadius,
                          body: body,
                          wave: ink,
                          glow: VuseColors.glow,
                        ),
                      ),
                    ),
                    Positioned(
                      left: glyph * 0.16,
                      right: glyph * 0.16,
                      top: glyph * 0.2,
                      height: glyph * 0.44,
                      child: ExcludeSemantics(
                        child: _SwapText(
                          id: '$index:${item.title}',
                          child: Center(
                            child: Text(
                              item.title,
                              textAlign: TextAlign.center,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              textScaler: MediaQuery.textScalerOf(context)
                                  .clamp(maxScaleFactor: 1.3),
                              style: VuseType.materialTitle.copyWith(
                                fontSize: _titleSize(item.title, glyph),
                                height: 1.12,
                                color: ink,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: glyph * 0.2,
                      right: glyph * 0.2,
                      top: glyph * 0.74,
                      height: glyph * 0.12,
                      child: ExcludeSemantics(
                        child: _SwapText(
                          id: '$index:${item.caption}',
                          delay: 0.15,
                          child: Center(
                            child: Text(
                              item.caption,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textScaler: MediaQuery.textScalerOf(context)
                                  .clamp(maxScaleFactor: 1.2),
                              style: TextStyle(
                                fontFamily: VuseType.sans,
                                fontSize: 13.5,
                                height: 1.25,
                                fontWeight: FontWeight.w500,
                                color: body.withValues(alpha: 0.92),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static double _titleSize(String title, double glyph) {
    final scale = (glyph / 340).clamp(0.7, 1.3);
    final base = switch (title.length) {
      <= 14 => 36.0,
      <= 26 => 31.0,
      <= 44 => 26.0,
      _ => 22.0,
    };
    return base * scale;
  }
}

class _SwapText extends StatelessWidget {
  const _SwapText({required this.id, required this.child, this.delay = 0});
  final String id;
  final Widget child;
  final double delay;

  @override
  Widget build(BuildContext context) {
    final still = !ambientMotion || MediaQuery.of(context).disableAnimations;
    return AnimatedSwitcher(
      duration: still ? Duration.zero : const Duration(milliseconds: 620),
      switchInCurve: Interval(
        0.35 + delay * 0.4,
        1,
        curve: Curves.easeOutCubic,
      ),
      switchOutCurve: const Interval(0.6, 1, curve: Curves.easeInCubic),
      layoutBuilder: (current, previous) =>
          Stack(alignment: Alignment.center, children: [...previous, ?current]),
      transitionBuilder: (child, animation) {
        final incoming = child.key == ValueKey(id);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(
              begin: Offset(0, incoming ? 0.22 : -0.18),
              end: Offset.zero,
            ).animate(animation),
            child: ScaleTransition(
              scale: Tween(begin: 0.94, end: 1.0).animate(animation),
              child: child,
            ),
          ),
        );
      },
      child: KeyedSubtree(key: ValueKey(id), child: child),
    );
  }
}

class _MorphGlyphPainter extends CustomPainter {
  _MorphGlyphPainter({
    required this.morph,
    required this.ambient,
    required this.fromRadius,
    required this.toRadius,
    required this.body,
    required this.wave,
    required this.glow,
  }) : super(repaint: Listenable.merge([morph, ambient]));

  final Animation<double> morph;
  final Animation<double> ambient;
  final double Function(double) fromRadius;
  final double Function(double) toRadius;
  final Color body;
  final Color wave;
  final Color glow;

  @override
  void paint(Canvas canvas, Size size) {
    final k = Curves.easeInOutCubic.transform(morph.value);
    final turn = ambient.value * 2 * math.pi;
    final breathe = 1 + math.sin(turn * 3) * 0.012;
    final rect = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width * 0.96 * breathe,
      height: size.height * 0.96 * breathe,
    );
    final spin = math.sin(turn) * 4 * _degree + (1 - k) * 10 * _degree;
    final path = radialPath(
      (t) {
        final a = fromRadius(t - spin);
        return a + (toRadius(t - spin) - a) * k;
      },
      rect,
      steps: 360,
    );
    canvas.drawPath(
      path.shift(const Offset(0, 10)),
      Paint()
        ..color = glow.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28),
    );
    canvas.drawPath(path, Paint()..color = body);
    canvas.save();
    canvas.clipPath(path);
    final top = rect.top + rect.height * 0.69;
    final amp = rect.height * 0.022;
    final phase = turn * 9;
    final water = Path()..moveTo(rect.left, rect.bottom);
    const n = 48;
    for (var i = 0; i <= n; i++) {
      final x = rect.left + rect.width * i / n;
      final y = top + math.sin(i / n * 2 * math.pi * 1.4 + phase) * amp;
      water.lineTo(x, y);
    }
    water
      ..lineTo(rect.right, rect.bottom)
      ..close();
    canvas.drawPath(water, Paint()..color = wave);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MorphGlyphPainter old) =>
      old.fromRadius != fromRadius ||
      old.toRadius != toRadius ||
      old.body != body ||
      old.wave != wave ||
      old.glow != glow;
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.ambient, this.palette) : super(repaint: ambient);
  final Animation<double> ambient;
  final VusePalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = palette.brightness == Brightness.dark;
    canvas.drawRect(Offset.zero & size, Paint()..color = palette.surface);
    final turn = ambient.value * 2 * math.pi;
    final span = size.longestSide;
    final blobs = <(Color, double, double, double, double, double)>[
      (palette.glow, 0.22, 0.18, 0.95, 1, 0),
      (palette.glowDeep, 0.82, 0.34, 0.9, 2, 1.3),
      (palette.primaryContainer, 0.3, 0.72, 0.85, 1, 2.6),
      (palette.glow, 0.78, 0.86, 0.7, 3, 4.1),
    ];
    for (final (color, x, y, reach, speed, offset) in blobs) {
      final center = Offset(
        size.width * (x + 0.16 * math.sin(turn * speed + offset)),
        size.height * (y + 0.1 * math.cos(turn * speed * 0.7 + offset)),
      );
      final radius = span * reach * (0.55 + 0.06 * math.sin(turn * 2 + offset));
      final alpha = dark ? 0.55 : 0.5;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: alpha * 0.35),
              color.withValues(alpha: 0),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
    final sweep = (ambient.value * 2) % 1;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(-1.6 + sweep * 3.2, -1),
          end: Alignment(-0.6 + sweep * 3.2, 1),
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: dark ? 0.035 : 0.12),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_AuroraPainter old) => !identical(old.palette, palette);
}

class _TodayDots extends StatelessWidget {
  const _TodayDots({
    required this.count,
    required this.index,
    required this.onSelect,
  });
  final int count;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    if (count < 2) return const SizedBox(height: 48);
    return SizedBox(
      height: 48,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelect(i),
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 20,
                  ),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    width: i == index ? 22 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: i == index
                          ? VuseColors.onSurface
                          : VuseColors.onSurface.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TodayAction extends StatelessWidget {
  const _TodayAction({
    required this.label,
    required this.icon,
    required this.onPressed,
  });
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: VuseColors.onSurface,
      foregroundColor: VuseColors.surface,
      minimumSize: const Size(160, 52),
      padding: const EdgeInsets.symmetric(horizontal: 28),
      shape: const StadiumBorder(),
      textStyle: const TextStyle(
        fontFamily: VuseType.sans,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(width: 10),
        Icon(icon, size: 20),
      ],
    ),
  );
}

class _TodayEmpty extends StatelessWidget {
  const _TodayEmpty({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: VuseSpace.edge),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.todayNothingOpen,
              textAlign: TextAlign.center,
              style: VuseType.contentBody.copyWith(color: VuseColors.onSurface),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: onAdd,
              child: Text(l10n.designHomeAddMaterial),
            ),
          ],
        ),
      ),
    );
  }
}
