import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '/backend/supabase/repositories/profile_customization_repository.dart';

Color profileColor(String hex) =>
    Color(int.parse(hex.substring(1), radix: 16) | 0xFF000000);

Color profileInk(Color background) =>
    background.computeLuminance() > .179 ? Colors.black : Colors.white;

class ProfileHeaderBackdrop extends StatelessWidget {
  const ProfileHeaderBackdrop({
    super.key,
    required this.style,
    required this.child,
    this.bytes,
    this.radius = const BorderRadius.vertical(bottom: Radius.circular(30)),
  });

  final ProfileCustomization style;
  final Widget child;
  final Uint8List? bytes;
  final BorderRadius radius;

  static Color inkFor(ProfileCustomization style,
      {bool hasLocalImage = false}) {
    if (hasLocalImage || style.coverPath.isNotEmpty) return Colors.white;
    final first = profileColor(style.background);
    final last = style.gradient.isEmpty ? first : profileColor(style.gradient);
    // Pick a single foreground that works across the entire header.
    final midpoint = Color.lerp(first, last, .5)!;
    if ([first, midpoint, last]
        .any((color) => color.computeLuminance() < .19)) {
      return Colors.white;
    }
    return Colors.black;
  }

  @override
  Widget build(BuildContext context) {
    final hasImage = bytes != null || style.coverPath.isNotEmpty;
    final ink = inkFor(style, hasLocalImage: bytes != null);
    final first = profileColor(style.background);
    final last = style.gradient.isEmpty ? first : profileColor(style.gradient);
    return ClipRRect(
      borderRadius: radius,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: first,
                gradient: style.gradient.isEmpty
                    ? null
                    : LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [first, last],
                      ),
              ),
            ),
          ),
          if (hasImage)
            Positioned.fill(
              child: bytes != null
                  ? Image.memory(bytes!, fit: BoxFit.cover)
                  : CachedNetworkImage(
                      imageUrl: style.coverUrl,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => const SizedBox.shrink(),
                    ),
            ),
          if (hasImage)
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x99000000), Color(0xD9000000)],
                  ),
                ),
              ),
            )
          else if (ink == Colors.white &&
              style.gradient.isNotEmpty &&
              (first.computeLuminance() > .18 || last.computeLuminance() > .18))
            const Positioned.fill(child: ColoredBox(color: Color(0x76000000))),
          child,
        ],
      ),
    );
  }
}
