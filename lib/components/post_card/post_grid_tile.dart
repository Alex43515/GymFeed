import '/components/post_media_frame/post_carousel.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '/backend/backend.dart';
import '/backend/media/photo_sizes.dart';
import '/components/post_type_badge/post_type_badge.dart';
import '/custom_code/widgets/media_request_headers.dart';
import '/flutter_flow/custom_functions.dart' as functions;

/// A post's still picture in a grid. A video shows its poster and a play mark;
/// no player is started, so a full grid stays light.
class PostGridTile extends StatelessWidget {
  const PostGridTile({super.key, required this.post, required this.onTap});

  final PostsRecord post;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final photo =
        post.postPhoto.isNotEmpty ? post.postPhoto : post.postPhotoFood;
    final isVideo = post.postVideo.isNotEmpty || post.postVideoFood.isNotEmpty;
    final still = photoFor(
        functions.bunnyCDNImagePath(
            post.videoThumbnail.isNotEmpty ? post.videoThumbnail : photo),
        480);
    const empty = ColoredBox(color: Color(0xFF171717));
    return InkWell(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (still.isEmpty)
              empty
            else
              CachedNetworkImage(
                imageUrl: still,
                httpHeaders: gymFeedMediaHeaders(still),
                fit: BoxFit.cover,
                placeholder: (_, __) => empty,
                errorWidget: (_, __, ___) => const ColoredBox(
                  color: Color(0xFF171717),
                  child: Icon(Icons.image_not_supported_outlined,
                      color: Color(0xFF666666)),
                ),
              ),
            if (isVideo)
              const Center(
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: Color(0x99000000),
                  child: Icon(Icons.play_arrow_rounded,
                      color: Colors.white, size: 22),
                ),
              ),
            Positioned(
              bottom: 7,
              right: 7,
              child: SeveralMediaBadge(postId: post.reference.id),
            ),
            if (post.foodPost)
              const Positioned(
                  top: 6, right: 6, child: FoodPostBadge(size: 24)),
          ],
        ),
      ),
    );
  }
}
