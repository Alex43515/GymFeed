import '/components/tags/linked_text.dart';
import '/flutter_flow/app_localization.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '/backend/backend.dart';
import '/components/post_type_badge/post_type_badge.dart';
import '/components/home_post_engagement/home_post_engagement_widget.dart';
import '/components/post_card/post_card_header.dart';
import '/components/post_card/like_burst.dart';
import '/components/post_card/post_like_mixin.dart';
import '/components/post_media_frame/post_carousel.dart';
import '/flutter_flow/custom_functions.dart' as functions;
import '/flutter_flow/flutter_flow_util.dart';
import '/pages/posts/comments/comments_widget.dart';

class FoodPostDetailsView extends StatefulWidget {
  const FoodPostDetailsView({super.key, required this.post});
  final PostsRecord post;

  @override
  State<FoodPostDetailsView> createState() => _FoodPostDetailsViewState();
}

class _FoodPostDetailsViewState extends State<FoodPostDetailsView>
    with PostLikeMixin<FoodPostDetailsView> {
  static const _green = Color(0xFF0EEA78);
  int _selectedTab = 0;

  @override
  PostsRecord get likePost => widget.post;
  @override
  bool get likesAllowed =>
      !widget.post.hasAllowLikes() || widget.post.allowLikes;
  @override
  bool get commentsAllowed =>
      !widget.post.hasAllowComments() || widget.post.allowComments;

  @override
  void initState() {
    super.initState();
    readLikeState();
    syncLikeState();
  }

  Future<void> _openMap() async {
    final value = widget.post.location.trim();
    if (value.isEmpty) return;
    final uri = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': value,
    });
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final rawPhoto =
        post.postPhoto.isNotEmpty ? post.postPhoto : post.postPhotoFood;
    final rawVideo =
        post.postVideo.isNotEmpty ? post.postVideo : post.postVideoFood;
    final photo = functions.bunnyCDNImagePath(rawPhoto);
    final video = functions.bunnyCDNVideoPath(rawVideo);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: kPostGutter),
            child: Stack(
              children: [
                PostCarousel(
                  postId: post.reference.id,
                  photoUrl: photo,
                  videoUrl: video,
                  thumbnailUrl: post.videoThumbnail.isEmpty
                      ? ''
                      : functions.bunnyCDNImagePath(post.videoThumbnail),
                  expanded: true,
                  onDoubleTap: doubleTapLike,
                  overlays: [LikeBurst(taps: likeBursts)],
                ),
                const Positioned(
                    top: 12, right: 12, child: FoodPostBadge(size: 32)),
              ],
            )),
        HomePostEngagementWidget(
          data: engagement,
          toggleLike: setLike,
          loadCounts: loadCounts,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kPostGutter),
          child: LinkedText(post.postCaption,
              style: const TextStyle(
                  color: Colors.white, fontFamily: 'Poppins', fontSize: 14)),
        ),
        if (post.callToActionEnabled && post.callToActionLink.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(kPostGutter, 14, kPostGutter, 0),
            child: FilledButton.icon(
              onPressed: () => launchUrl(Uri.parse(post.callToActionLink),
                  mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new_rounded),
              label: Text(post.callToActionText.isEmpty
                  ? context.uiText('Learn more')
                  : post.callToActionText),
              style: FilledButton.styleFrom(
                backgroundColor: _green,
                foregroundColor: const Color(0xFF07150D),
                minimumSize: const Size.fromHeight(50),
              ),
            ),
          ),
        const SizedBox(height: 18),
        Row(
          key: const Key('food-details-tabs'),
          children: [
            _tabButton(context.uiText('Comments'), 0),
            _tabButton(context.uiText('Info'), 1),
          ],
        ),
        ColoredBox(
          color: const Color(0xFF080808),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: KeyedSubtree(
              key: ValueKey(_selectedTab),
              child: _selectedTab == 0 ? _comments(post) : _info(post),
            ),
          ),
        ),
      ],
    );
  }

  Widget _tabButton(String label, int index) {
    final selected = _selectedTab == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedTab = index),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                width: 2.5,
                color: selected ? _green : const Color(0xFF202020),
              ),
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? Colors.white : const Color(0xFF888888),
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _comments(PostsRecord post) {
    return StreamBuilder<List<CommentsRecord>>(
      stream: queryCommentsRecord(parent: post.reference, limit: 20),
      builder: (context, snapshot) {
        final comments = snapshot.data ?? const <CommentsRecord>[];
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: _green));
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(kPostGutter, 14, kPostGutter, 30),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (comments.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 50),
                child: Text(context.uiText('No comments yet.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF888888))),
              ),
            for (final comment in comments)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF173A25),
                  child: Icon(Icons.person_rounded, color: _green),
                ),
                title: Text(comment.comment,
                    style: const TextStyle(color: Colors.white, fontSize: 14)),
              ),
            FilledButton(
              onPressed: () => context.pushNamed(
                CommentsWidget.routeName,
                queryParameters: {
                  'post': serializeParam(
                      post.reference, ParamType.DocumentReference),
                }.withoutNulls,
              ),
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF191919),
                  foregroundColor: _green),
              child: Text(context.uiText('Add a comment')),
            ),
          ]),
        );
      },
    );
  }

  Widget _info(PostsRecord post) {
    final rows = <MapEntry<String, String>>[
      MapEntry('Meal', post.postTitleFood),
      MapEntry(context.uiText('Description'), post.postDescriptionFood),
      MapEntry(context.uiText('Meal type'), post.mealType),
      MapEntry(context.uiText('Preparation time'), post.cookingTime),
      MapEntry('Calories', post.hasCalories() ? '${post.calories} kcal' : ''),
      MapEntry('Protein', post.hasProtein() ? '${post.protein} g' : ''),
      MapEntry('Carbs', post.carbs),
      MapEntry('Fat', post.fats),
      MapEntry(context.uiText('Nutrition facts'), post.nutritionFacts),
      MapEntry(context.uiText('Recipe & preparation'), post.recepie),
    ].where((entry) => entry.value.trim().isNotEmpty).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(kPostGutter, 14, kPostGutter, 30),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final entry in rows)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: const Color(0xFF151515),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: const Color(0xFF292929)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.uiText(entry.key),
                    style: const TextStyle(
                        color: _green,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 5),
                Text(entry.value,
                    style: const TextStyle(color: Colors.white, fontSize: 14)),
              ],
            ),
          ),
        if (post.location.isNotEmpty)
          ListTile(
            key: const Key('food-post-location-link'),
            onTap: _openMap,
            tileColor: const Color(0xFF151515),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
            leading: const Icon(Icons.location_on_rounded, color: _green),
            title: Text(post.location,
                style: const TextStyle(color: Colors.white, fontSize: 13)),
            trailing: const Icon(Icons.open_in_new_rounded, color: _green),
          ),
      ]),
    );
  }
}
