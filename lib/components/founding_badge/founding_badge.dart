import 'package:flutter/material.dart';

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
    this.onDark = false,
    this.padding = EdgeInsets.zero,
  });

  final String userId;
  final bool compact;
  final String badgeStyle;
  final Color accentColor;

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
        final label = 'Founding Member ${formatFoundingNumber(number)}';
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
        final badgeColor = widget.badgeStyle == 'silver'
            ? const Color(0xFF64748B)
            : widget.badgeStyle == 'glow'
                ? widget.accentColor
                : _foundingGold;
        final badge = Container(
          key: const Key('founding-badge-full'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: badgeColor.withValues(alpha: 0.14),
            gradient: widget.badgeStyle == 'silver'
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
              Icon(Icons.star_rounded, size: 14, color: badgeColor),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: widget.onDark
                      ? Colors.white
                      : widget.badgeStyle == 'gold'
                          ? const Color(0xFF6B4E00)
                          : badgeColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );
        final result = Padding(padding: widget.padding, child: badge);
        return widget.badgeStyle == 'glow' &&
                !MediaQuery.disableAnimationsOf(context)
            ? _FoundingPulse(child: result)
            : result;
      },
    );
  }
}

class _FoundingPulse extends StatefulWidget {
  const _FoundingPulse({required this.child});
  final Widget child;
  @override
  State<_FoundingPulse> createState() => _FoundingPulseState();
}

class _FoundingPulseState extends State<_FoundingPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation =
      AnimationController(vsync: this, duration: const Duration(seconds: 2))
        ..repeat(reverse: true);
  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
      opacity: Tween<double>(begin: .65, end: 1).animate(_animation),
      child: widget.child);
}
