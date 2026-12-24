import 'package:flutter/material.dart';

import '/flutter_flow/custom_icons.dart';
import '/flutter_flow/flutter_flow_theme.dart';

/// The big icon that pops up over a photo or video on a double tap. It plays
/// each time [taps] changes and never blocks touches.
class LikeBurst extends StatefulWidget {
  const LikeBurst({super.key, required this.taps});

  final ValueNotifier<int> taps;

  @override
  State<LikeBurst> createState() => _LikeBurstState();
}

class _LikeBurstState extends State<LikeBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.4,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.elasticOut)),
      weight: 55,
    ),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 30),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 0.0,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 15,
    ),
  ]).animate(_controller);

  @override
  void initState() {
    super.initState();
    widget.taps.addListener(_play);
  }

  @override
  void didUpdateWidget(covariant LikeBurst oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.taps == widget.taps) return;
    oldWidget.taps.removeListener(_play);
    widget.taps.addListener(_play);
  }

  @override
  void dispose() {
    widget.taps.removeListener(_play);
    _controller.dispose();
    super.dispose();
  }

  void _play() => _controller.forward(from: 0);

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Center(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, icon) => _controller.isAnimating
            ? Transform.scale(scale: _scale.value, child: icon)
            : const SizedBox.shrink(),
        child: Icon(
          FFIcons.k02012,
          key: const Key('like-burst'),
          color: FlutterFlowTheme.of(context).primary,
          size: 120,
        ),
      ),
    ),
  );
}
