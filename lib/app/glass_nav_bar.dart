import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class GlassNavItem {
  const GlassNavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Barra de abas flutuante, no estilo Liquid Glass da Apple: uma pílula de
/// vidro que desfoca o conteúdo por trás, com uma cápsula que desliza até a
/// aba escolhida. Dá para tocar ou arrastar o dedo entre as abas.
class GlassNavBar extends StatefulWidget {
  const GlassNavBar({
    required this.items,
    required this.currentIndex,
    required this.onSelected,
    super.key,
  });

  final List<GlassNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onSelected;

  static const height = 64.0;
  static const _margin = 16.0;
  static const _inset = 4.0;

  /// Distância até a borda de baixo. No iOS a pílula invade um pouco a área
  /// do indicador de início, como nas barras do sistema; no Android, os
  /// botões de navegação precisam ficar livres.
  static double bottomMargin(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    return defaultTargetPlatform == TargetPlatform.iOS
        ? math.max(safe - 12, 12)
        : math.max(safe + 4, 12);
  }

  @override
  State<GlassNavBar> createState() => _GlassNavBarState();
}

class _GlassNavBarState extends State<GlassNavBar> {
  /// Posição da cápsula durante o arraste (0 = primeira aba); nula parada.
  double? _drag;

  void _onDrag(double dx, double slot) => setState(
    () => _drag = (dx / slot - 0.5).clamp(0, widget.items.length - 1),
  );

  void _endDrag() {
    final target = _drag?.round();
    setState(() => _drag = null);
    if (target != null && target != widget.currentIndex) _select(target);
  }

  void _select(int index) {
    if (index != widget.currentIndex) {
      HapticFeedback.selectionClick().ignore();
    }
    widget.onSelected(index);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // Com alto contraste, o vidro vira uma superfície sólida.
    final opaque = MediaQuery.highContrastOf(context);
    final radius = BorderRadius.circular(GlassNavBar.height / 2);
    final glass = isDark ? const Color(0xFF26302D) : Colors.white;
    final count = widget.items.length;
    final position = _drag ?? widget.currentIndex.toDouble();

    return Padding(
      padding: EdgeInsets.fromLTRB(
        GlassNavBar._margin,
        0,
        GlassNavBar._margin,
        GlassNavBar.bottomMargin(context),
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: CustomPaint(
            painter: _ShadowPainter(isDark: isDark),
            child: ClipRRect(
              borderRadius: radius,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        glass.withValues(alpha: opaque ? 1 : 0.72),
                        glass.withValues(alpha: opaque ? 1 : 0.52),
                      ],
                    ),
                  ),
                  child: CustomPaint(
                    foregroundPainter: _RimPainter(isDark: isDark),
                    child: SizedBox(
                      height: GlassNavBar.height,
                      child: Padding(
                        padding: const EdgeInsets.all(GlassNavBar._inset),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final slot = constraints.maxWidth / count;
                            return GestureDetector(
                              onHorizontalDragUpdate: (d) =>
                                  _onDrag(d.localPosition.dx, slot),
                              onHorizontalDragEnd: (_) => _endDrag(),
                              onHorizontalDragCancel: _endDrag,
                              child: Stack(
                                children: [
                                  AnimatedPositioned(
                                    duration: reduceMotion || _drag != null
                                        ? Duration.zero
                                        : const Duration(milliseconds: 420),
                                    curve: Curves.easeOutBack,
                                    left: slot * position,
                                    width: slot,
                                    top: 0,
                                    bottom: 0,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: scheme.primary.withValues(
                                          alpha: isDark ? 0.24 : 0.13,
                                        ),
                                        borderRadius: radius,
                                      ),
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      for (final (i, item)
                                          in widget.items.indexed)
                                        Expanded(
                                          child: _Tab(
                                            item: item,
                                            selected: i == position.round(),
                                            onTap: () => _select(i),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.item, required this.selected, required this.onTap});

  final GlassNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = selected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              selected ? item.selectedIcon : item.icon,
              color: color,
              size: 24,
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              // Fonte grande: encolhe para caber na aba.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  item.label,
                  maxLines: 1,
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.3),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: color,
                    letterSpacing: 0,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fio de luz em volta do vidro: forte em cima, some no meio e volta de
/// leve embaixo.
class _RimPainter extends CustomPainter {
  const _RimPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.5);
    final light = isDark ? 0.35 : 0.95;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: light),
            Colors.white.withValues(alpha: light * 0.2),
            Colors.white.withValues(alpha: light * 0.5),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RimPainter oldDelegate) => oldDelegate.isDark != isDark;
}

/// Sombra só do lado de fora da pílula: por baixo, escureceria o vidro.
class _ShadowPainter extends CustomPainter {
  const _ShadowPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final pill = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(pill.outerRect.inflate(64))
      ..addRRect(pill);
    canvas
      ..save()
      ..clipPath(outside)
      ..drawRRect(
        pill.shift(const Offset(0, 6)),
        Paint()
          ..color = Colors.black.withValues(alpha: isDark ? 0.5 : 0.16)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_ShadowPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
