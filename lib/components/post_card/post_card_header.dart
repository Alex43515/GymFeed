import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '/backend/backend.dart';
import '/custom_code/widgets/media_request_headers.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/custom_functions.dart' as functions;
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';

/// Distance of everything in a post card from the edge of the screen: author,
/// photo, buttons and caption start on the same line.
const double kPostGutter = 12;

/// Author, place and the "more" button above a post's photo.
class PostCardHeader extends StatelessWidget {
  const PostCardHeader({
    super.key,
    required this.author,
    required this.location,
    required this.locationKey,
    required this.onOpenProfile,
    required this.onMore,
    this.nameBadge,
    this.typeBadge,
  });

  final UsersRecord author;
  final String location;
  final Key locationKey;
  final VoidCallback onOpenProfile;
  final VoidCallback onMore;
  final Widget? nameBadge;
  final Widget? typeBadge;

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final photo = functions.bunnyCDNImagePath(author.photoUrl);
    return Padding(
      // The "more" button carries its own 8 px around the icon.
      padding: const EdgeInsets.fromLTRB(kPostGutter, 0, kPostGutter - 8, 10),
      child: Row(
        children: [
          InkWell(
            onTap: onOpenProfile,
            customBorder: const CircleBorder(),
            child: Container(
              width: 40,
              height: 40,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: theme.secondary,
                shape: BoxShape.circle,
              ),
              child: photo.isEmpty
                  ? Icon(Icons.person_rounded,
                      color: theme.secondaryText, size: 24)
                  : CachedNetworkImage(
                      imageUrl: photo,
                      httpHeaders: gymFeedMediaHeaders(photo),
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => Icon(Icons.person_rounded,
                          color: theme.secondaryText, size: 24),
                    ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: onOpenProfile,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          author.username.isEmpty ? 'user' : author.username,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodyMedium.override(
                            fontFamily: 'Poppins',
                            fontSize: 15,
                            letterSpacing: 0,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (nameBadge != null) nameBadge!,
                    ],
                  ),
                ),
                if (location.isNotEmpty)
                  InkWell(
                    key: locationKey,
                    onTap: () => launchURL(
                      'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(location)}',
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.location_on_outlined,
                            color: theme.primary, size: 14),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            location,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodyMedium.override(
                              fontFamily: 'Poppins',
                              color: theme.primary,
                              fontSize: 12,
                              letterSpacing: 0,
                              fontWeight: FontWeight.normal,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (typeBadge != null) ...[const SizedBox(width: 8), typeBadge!],
          IconButton(
            onPressed: onMore,
            tooltip: context.uiText('More options'),
            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
            style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            padding: EdgeInsets.zero,
            icon: Icon(FFIcons.kmore, color: theme.tertiary, size: 24),
          ),
        ],
      ),
    );
  }
}
