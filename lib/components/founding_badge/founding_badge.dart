import 'dart:math' as math;

import 'package:flutter/material.dart';

import '/flutter_flow/app_localization.dart';

import '/backend/supabase/repositories/founding_repository.dart';

const _foundingGold = Color(0xFFE8B339);

/// Shows the Founding Member badge for [userId], or nothing if the user is
/// not one of the first 1,000.
///
/// [compact] is the small star used next to a name in the feed. The full
/// version ("Founding Member #0142") is used on profiles.
class FoundingBadge extends StatefulWidget {
  const FoundingBadge({
    super.key,
    required this.userId,
    this.compact = false,
    this.badgeStyle = 'gold',
    this.accentColor = const Color(0xFF176D43),
    this.color,
    this.animation,
    this.onDark = false,
    this.padding = EdgeInsets.zero,
  });

  final String userId;
  final bool compact;
  final String badgeStyle;
  final Color accentColor;
  final Color? color;
  final String? animation;

  /// Light text for dark backgrounds (full badge only).
  final bool onDark;

  /// Space around the full badge, applied only when the badge is shown.
  final EdgeInsets padding;

  @override
  State<FoundingBadge> createState() => _FoundingBadgeState();
}

class _FoundingBadgeState extends State<FoundingBadge> {
  @override
  void initState() {
    super.initState();
    FoundingRegistry.instance.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.userId.isEmpty) return const SizedBox.shrink();
    return ValueListenableBuilder<Map<String, int>>(
      valueListenable: FoundingRegistry.instance.numbers,
      builder: (context, numbers, _) {
        final number = numbers[widget.userId];
        if (number == null) return const SizedBox.shrink();
        final label = context
            .uiText('Founding Member {0}', [formatFoundingNumber(number)]);
        if (widget.compact) {
          return Padding(
            padding: const EdgeInsets.only(left: 5),
            child: Tooltip(
              message: label,
              child: Semantics(
                label: label,
                child: Container(
                  key: const Key('founding-badge-compact'),
                  width: 16,
                  height: 16,
                  decoration: const BoxDecoration(
                    color: _foundingGold,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.star_rounded,
                      size: 12, color: Colors.white),
                ),
              ),
            ),
          );
        }
        final badgeColor = widget.color ??
            (widget.badgeStyle == 'silver'
                ? const Color(0xFF64748B)
                : widget.badgeStyle == 'glow'
                    ? widget.accentColor
                    : _foundingGold);
        final solid =
            widget.color != null || widget.onDark || widget.animation != null;
        final fill = widget.color ??
            (widget.badgeStyle == 'silver'
                ? const Color(0xFFE2E8F0)
                : Color.lerp(badgeColor, Colors.white, .72)!);
        final ink = solid
            ? (fill.computeLuminance() > .179 ? Colors.black : Colors.white)
            : widget.badgeStyle == 'gold'
                ? const Color(0xFF6B4E00)
                : badgeColor;
        final motion =
            widget.animation ?? (widget.badgeStyle == 'glow' ? 'fade' : 'none');
        Widget badge = Container(
          key: const Key('founding-badge-full'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: solid ? fill : badgeColor.withValues(alpha: 0.14),
            gradient: widget.color == null && widget.badgeStyle == 'silver'
                ? const LinearGradient(colors: [
                    Color(0xFFE2E8F0),
                    Colors.white,
                    Color(0xFFCBD5E1)
                  ])
                : null,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: badgeColor.withValues(alpha: 0.6)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.star_rounded,
                  size: 14, color: solid ? ink : badgeColor),
              const SizedBox(width: 4),
              Flexible(
                  child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              )),
            ],
          ),
        );
        if (motion != 'none' && !MediaQuery.disableAnimationsOf(context)) {
          badge = _BadgeMotion(
              key: ValueKey(motion),
              motion: motion,
              color: badgeColor,
              child: badge);
        }
        return Padding(padding: widget.padding, child: badge);
      },
    );
  }
}

class _BadgeMotion extends StatefulWidget {
  const _BadgeMotion(
      {super.key,
      required this.motion,
      required this.color,
      required this.child});
  final String motion;
  final Color color;
  final Widget child;
  @override
  State<_BadgeMotion> createState() => _BadgeMotionState();
}

class _BadgeMotionState extends State<_BadgeMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2800))
    ..repeat();
  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _animation,
        child: widget.child,
        builder: (context, child) {
          final t = _animation.value;
          final wave = math.sin(t * 2 * math.pi);
          final beat = (1 - math.cos(t * 2 * math.pi)) / 2;
          final arrival =
              Curves.easeOutCubic.transform((t * 4).clamp(0.0, 1.0));
          final exit = ((1 - t) * 5).clamp(0.0, 1.0);
          return switch (widget.motion) {
            'pulse' => Transform.scale(scale: 1 + .065 * wave, child: child),
            'fade' => Opacity(opacity: .08 + .92 * beat, child: child),
            'pop' => Transform.scale(
                scale: 1 + .12 * math.pow(beat, 7).toDouble(), child: child),
            'float' =>
              Transform.translate(offset: Offset(0, 3 * wave), child: child),
            'sway' => Transform.rotate(angle: .055 * wave, child: child),
            'glow' => DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: [
                    BoxShadow(
                      color: widget.color.withValues(alpha: .18 + .38 * beat),
                      blurRadius: 3 + 13 * beat,
                      spreadRadius: 2 * beat,
                    )
                  ],
                ),
                child: child),
            'shine' => ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: Stack(children: [
                  child!,
                  Positioned.fill(
                      child: IgnorePointer(
                          child: DecoratedBox(
                    decoration: BoxDecoration(
                        gradient: LinearGradient(
                      begin: Alignment(-3 + 6 * t, -.4),
                      end: Alignment(-2 + 6 * t, .4),
                      colors: const [
                        Colors.transparent,
                        Colors.white54,
                        Colors.transparent
                      ],
                    )),
                  ))),
                ]),
              ),
            'sparkle' => Stack(clipBehavior: Clip.none, children: [
                child!,
                Positioned(
                  right: -3,
                  top: -5,
                  child: Opacity(
                    opacity: math.pow(beat, 3).toDouble(),
                    child: Transform.rotate(
                        angle: t * 2 * math.pi,
                        child: const Icon(Icons.auto_awesome,
                            color: Color(0xFFFFDB79), size: 16)),
                  ),
                ),
              ]),
            'slide' => Opacity(
                opacity: arrival * exit,
                child: Transform.translate(
                    offset: Offset(-14 * (1 - arrival), 0), child: child)),
            'reveal' => ClipRect(
                  child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) => LinearGradient(
                    colors: const [Colors.white, Colors.transparent],
                    stops: [
                      (arrival * exit - .08).clamp(0.0, 1.0),
                      arrival * exit
                    ],
                  ).createShader(bounds),
                  child: child,
                ),
              )),
            _ => child!,
          };
        },
      );
}
