import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '/backend/supabase/supabase.dart';
import '/backend/supabase/repositories/profile_customization_repository.dart';
import '/backend/supabase/repositories/founding_repository.dart';
import '/components/profile_customization/profile_customization_editor.dart';
import '/components/profile_customization/profile_training_stats.dart';

import '/backend/backend.dart';
import '/backend/supabase/repositories/profile_repository.dart';
import '/backend/supabase/repositories/training_plan_repository.dart';
import '/backend/supabase/repositories/training_repository.dart';
import '/components/first_run/tour_anchor.dart';
import '/components/founding_badge/founding_badge.dart';
import '/components/nav_bar/nav_bar_widget.dart';
import '/components/post_type_badge/post_type_badge.dart';
import '/components/profile_follow_list/profile_follow_list_widget.dart';
import '/components/profile_story_avatar/profile_story_avatar_widget.dart';
import '/flutter_flow/custom_functions.dart' as functions;
import '/flutter_flow/flutter_flow_util.dart';
import '/index.dart';
import '/ai_workout/coach_events/event_details_sheet.dart';
import '/workout/plans/training_plan_detail_widget.dart';
import '/workout/plans/training_plan_models.dart';
import '/workout/plans/training_plan_ui.dart';

class MobileProfileView extends StatefulWidget {
  const MobileProfileView({
    super.key,
    required this.profile,
    required this.isSelf,
    this.initialTab = 0,
    this.followerCount,
    this.followingCount,
    this.isFollowing = false,
    this.followBusy = false,
    this.onFollow,
    this.onMessage,
    this.onEdit,
    this.onShare,
    this.onMore,
    this.onBack,
  });

  final UsersRecord profile;
  final bool isSelf;
  final int initialTab;
  final int? followerCount;
  final int? followingCount;
  final bool isFollowing;
  final bool followBusy;
  final VoidCallback? onFollow;
  final VoidCallback? onMessage;
  final VoidCallback? onEdit;
  final VoidCallback? onShare;
  final VoidCallback? onMore;
  final VoidCallback? onBack;

  @override
  State<MobileProfileView> createState() => _MobileProfileViewState();
}

class _MobileProfileViewState extends State<MobileProfileView> {
  ProfileCustomization _style = const ProfileCustomization();
  bool _founding = false;
  int? _publicPostCount;
  Future<List<PostsRecord>>? _pinned;
  Future<void> _loadStyle() async {
    final uid = _userId;
    await FoundingRegistry.instance.ensureLoaded();
    ProfileCustomization style;
    try {
      style = await ProfileCustomizationRepository().load(uid);
    } catch (_) {
      style = const ProfileCustomization();
    }
    if (!mounted || uid != _userId) return;
    int? postCount;
    if (style.statsShown.contains('posts')) {
      try {
        postCount = await supabase
            .from('posts')
            .count(CountOption.exact)
            .eq('user_id', uid)
            .eq('deleted', false);
      } catch (_) {}
    }
    if (!mounted || uid != _userId) return;
    final pins = style.pinnedPostIds.isEmpty
        ? null
        : supabase
            .from('posts')
            .select()
            .eq('user_id', uid)
            .eq('deleted', false)
            .inFilter('id', style.pinnedPostIds)
            .then((rows) {
            final posts = rows.map((r) => PostsRecord.fromSupabase(r)).toList();
            posts.sort((a, b) => style.pinnedPostIds
                .indexOf(a.reference.id)
                .compareTo(style.pinnedPostIds.indexOf(b.reference.id)));
            return posts;
          });
    setState(() {
      _style = style;
      _publicPostCount = postCount;
      _founding = FoundingRegistry.instance.numberFor(uid) != null;
      _pinned = pins;
    });
  }

  Future<void> _customize() async {
    final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => const ProfileCustomizationEditor()));
    if (saved == true && mounted) await _loadStyle();
  }

  static const _green = Color(0xFF0EEA78);
  late int _tab;
  Future<List<PostsRecord>>? _posts;
  Future<List<PostsRecord>>? _tagged;
  Future<List<UserTrainingsRecord>>? _trainings;
  Future<List<TrainingPlan>>? _plans;
  Future<ProfileSocialState>? _social;

  String get _userId {
    final uid = widget.profile.uid.trim();
    return uid.isEmpty ? widget.profile.reference.id : uid;
  }

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 3);
    _bindData();
  }

  @override
  void didUpdateWidget(covariant MobileProfileView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldUid = oldWidget.profile.uid.trim();
    final oldUserId = oldUid.isEmpty ? oldWidget.profile.reference.id : oldUid;
    if (oldUserId != _userId) {
      _bindData();
    }
  }

  void _bindData() {
    _loadStyle();
    _posts = null;
    _tagged = null;
    _trainings = null;
    _plans = null;
    _social = widget.followerCount == null || widget.followingCount == null
        ? ProfileRepository().socialState(_userId)
        : null;
  }

  Future<void> _openConnections(int initialTab) async {
    final userId = _userId;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => ProfileFollowListWidget(
        userId: userId,
        initialTab: initialTab,
      ),
    ));
    if (mounted && widget.isSelf && _userId == userId) {
      final social = ProfileRepository().socialState(userId);
      setState(() {
        _social = social;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF080808),
      body: Stack(
        children: [
          CustomScrollView(
            key: PageStorageKey<String>('profile-$_userId'),
            slivers: [
              SliverToBoxAdapter(child: _header()),
              SliverToBoxAdapter(child: _tabs()),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
                sliver: SliverToBoxAdapter(child: _content()),
              ),
            ],
          ),
          if (widget.isSelf)
            const Align(
              alignment: Alignment.bottomCenter,
              child: NavBarWidget(
                selectPageIndex: 5,
                hidden: false,
                overlay: true,
              ),
            ),
        ],
      ),
    );
  }

  Widget _header() {
    return FutureBuilder<ProfileSocialState>(
      future: _social,
      builder: (context, snapshot) {
        final followers =
            widget.followerCount ?? snapshot.data?.followerCount ?? 0;
        final following =
            widget.followingCount ?? snapshot.data?.followingCount ?? 0;
        return Container(
          padding: EdgeInsets.fromLTRB(
              18, MediaQuery.paddingOf(context).top + 10, 18, 20),
          decoration: BoxDecoration(
            color: profileColor(_style.background),
            borderRadius:
                const BorderRadius.vertical(bottom: Radius.circular(30)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  if (!widget.isSelf)
                    IconButton(
                      key: const Key('profile-back'),
                      onPressed: widget.onBack,
                      icon: const Icon(Icons.arrow_back_ios_new_rounded),
                    )
                  else
                    const SizedBox(width: 48),
                  Expanded(
                    child: Text(
                      '@${widget.profile.username}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.black,
                          fontSize: 18,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    key: const Key('profile-more'),
                    onPressed: widget.onMore,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.more_horiz_rounded),
                  ),
                ],
              ),
              if (_style.coverPath.isNotEmpty ||
                  _style.gradient.isNotEmpty) ...[
                ProfileCover(style: _style),
                const SizedBox(height: 12),
              ],
              Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: _founding
                          ? Border.all(
                              color: profileColor(_style.accent), width: 3)
                          : null),
                  child: ProfileStoryAvatarWidget(
                    userId: _userId,
                    photoUrl: widget.profile.photoUrl,
                    isCurrentUser: widget.isSelf,
                  )),
              const SizedBox(height: 8),
              if (widget.profile.displayName.isNotEmpty)
                Text(widget.profile.displayName,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.black,
                        fontSize: 20,
                        fontWeight: FontWeight.w700)),
              if (_style.tagline.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(_style.tagline,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: profileColor(_style.accent),
                            fontWeight: FontWeight.w600))),
              if (widget.isSelf && _founding)
                TextButton.icon(
                    onPressed: _customize,
                    icon: Icon(Icons.palette_outlined,
                        color: profileColor(_style.accent)),
                    label: Text('Customize profile',
                        style: TextStyle(color: profileColor(_style.accent)))),
              FoundingBadge(
                userId: _userId,
                badgeStyle: _style.badgeStyle,
                accentColor: profileColor(_style.accent),
                padding: const EdgeInsets.only(top: 6),
              ),
              if (widget.profile.bio.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(widget.profile.bio,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFF333333))),
              ],
              if (widget.profile.website.trim().isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(widget.profile.website,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Color(0xFF176D43), fontWeight: FontWeight.w600)),
              ],
              const SizedBox(height: 16),
              Row(
                children: widget.isSelf
                    ? [
                        _headerButton('Edit profile', widget.onEdit,
                            background: _founding
                                ? profileColor(_style.accent)
                                : Colors.black,
                            foreground: Colors.white),
                        const SizedBox(width: 10),
                        _headerButton('Share profile', widget.onShare,
                            background: const Color(0xFFAAB5BF),
                            foreground: Colors.white,
                            tourId: 'profile-share'),
                      ]
                    : [
                        _headerButton(
                            widget.isFollowing ? 'Following' : 'Follow',
                            widget.followBusy ? null : widget.onFollow,
                            background: widget.isFollowing
                                ? const Color(0xFF202020)
                                : (_founding
                                    ? profileColor(_style.accent)
                                    : Colors.black),
                            foreground: Colors.white),
                        const SizedBox(width: 10),
                        _headerButton('Message', widget.onMessage,
                            background: _founding
                                ? profileColor(_style.accent)
                                : _green,
                            foreground:
                                _founding ? Colors.white : Colors.black),
                      ],
              ),
              const SizedBox(height: 18),
              if (_style.statsShown.length == 3) ...[
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) _divider(),
                    _stat(profileStatLabels[_style.statsShown[i]] ?? '',
                        _statValue(_style.statsShown[i], followers, following),
                        onTap: _style.statsShown[i] == 'followers'
                            ? () => _openConnections(0)
                            : _style.statsShown[i] == 'following'
                                ? () => _openConnections(1)
                                : null),
                  ]
                ]),
                if (_style.statsSnapshot['shared_at'] != null)
                  Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                          'Training stats shared ${_style.statsSnapshot['shared_at'].toString().split('T').first}',
                          style: const TextStyle(
                              color: Colors.black54, fontSize: 11))),
              ] else
                Row(
                  children: [
                    _stat('Level', '★'),
                    _divider(),
                    _stat('Followers', '$followers',
                        onTap: () => _openConnections(0)),
                    _divider(),
                    _stat('Following', '$following',
                        onTap: () => _openConnections(1)),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  String _statValue(String key, int followers, int following) {
    if (key == 'posts') return _publicPostCount?.toString() ?? '—';
    if (key == 'followers') return '$followers';
    if (key == 'following') return '$following';
    final value = _style.statsSnapshot[key];
    if (value is! num) return '—';
    final text = value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toStringAsFixed(1);
    return ['volume', 'heaviest'].contains(key)
        ? '$text ${_style.statsSnapshot['unit'] ?? 'kg'}'
        : text;
  }

  Widget _headerButton(String label, VoidCallback? onPressed,
      {required Color background, required Color foreground, String? tourId}) {
    return Expanded(
      child: _tourAnchored(
        tourId,
        SizedBox(
          height: 48,
          child: FilledButton(
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              backgroundColor: background,
              foregroundColor: foreground,
              disabledBackgroundColor: background.withValues(alpha: .6),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
            child: Text(label,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }

  Widget _tourAnchored(String? id, Widget child) =>
      id == null ? child : TourAnchor(id: id, child: child);

  Widget _stat(String label, String value, {VoidCallback? onTap}) => Expanded(
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(value,
                    style: TextStyle(
                        color: label == 'Level' ? _green : Colors.black,
                        fontSize: label == 'Level' ? 28 : 20,
                        fontWeight: FontWeight.w800)),
                Text(label,
                    style: const TextStyle(color: Colors.black, fontSize: 13)),
              ],
            ),
          ),
        ),
      );

  Widget _divider() => Container(width: 1.5, height: 43, color: Colors.black);

  Widget _tabs() {
    const labels = ['Posts', 'Tagged', 'Workout', 'Plans'];
    return Row(
      children: List.generate(labels.length, (index) {
        final selected = _tab == index;
        return Expanded(
          child: InkWell(
            key: Key('profile-tab-$index'),
            onTap: () => setState(() => _tab = index),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 17),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                      color: selected
                          ? (_founding
                              ? Color.lerp(profileColor(_style.accent),
                                  Colors.white, .35)!
                              : _green)
                          : Colors.transparent,
                      width: 3),
                ),
              ),
              child: Text(labels[index],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: selected ? Colors.white : const Color(0xFF777777),
                      fontSize: 16,
                      fontWeight: FontWeight.w700)),
            ),
          ),
        );
      }),
    );
  }

  Widget _content() {
    if (_tab == 2) return _workoutList();
    if (_tab == 3) return _planList();
    if (_tab == 0) {
      final posts = _posts ??= queryPostsByUserStream(_userId).first;
      if (_pinned != null)
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text('Pinned posts',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold))),
          _postGrid(_pinned!, emptyLabel: '', onRetry: () => _loadStyle()),
          const SizedBox(height: 14),
          _postGrid(
              posts.then((items) => items
                  .where((p) => !_style.pinnedPostIds.contains(p.reference.id))
                  .toList()),
              emptyLabel: '',
              onRetry: () => setState(() => _posts = null)),
        ]);
      return _postGrid(posts,
          emptyLabel: 'No posts yet',
          onRetry: () => setState(() => _posts = null));
    }
    final tagged = _tagged ??= queryTaggedPostsByUserStream(_userId).first;
    return _postGrid(tagged,
        emptyLabel: 'No tagged posts yet',
        onRetry: () => setState(() => _tagged = null));
  }

  Widget _postGrid(Future<List<PostsRecord>> postsFuture,
      {required String emptyLabel, required VoidCallback onRetry}) {
    return FutureBuilder<List<PostsRecord>>(
      future: postsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox(
              height: 180,
              child: Center(child: CircularProgressIndicator(color: _green)));
        }
        if (snapshot.hasError) return _loadError('posts', onRetry);
        final posts = snapshot.data ?? const <PostsRecord>[];
        if (posts.isEmpty) return _empty(emptyLabel);
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 4,
            mainAxisSpacing: 4,
            childAspectRatio: .82,
          ),
          itemCount: posts.length,
          itemBuilder: (context, index) => _postTile(posts[index]),
        );
      },
    );
  }

  Widget _postTile(PostsRecord post) {
    final rawPhoto =
        post.postPhoto.isNotEmpty ? post.postPhoto : post.postPhotoFood;
    final rawVideo =
        post.postVideo.isNotEmpty ? post.postVideo : post.postVideoFood;
    final thumb = post.videoThumbnail.isNotEmpty
        ? functions.bunnyCDNImagePath(post.videoThumbnail)
        : functions.bunnyCDNImagePath(rawPhoto);
    return InkWell(
      onTap: () => context.pushNamed(
        PostDetailsWidget.routeName,
        queryParameters: {
          'post': serializeParam(post.reference, ParamType.DocumentReference),
        }.withoutNulls,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (thumb.isNotEmpty)
              CachedNetworkImage(
                imageUrl: thumb,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => const ColoredBox(
                  color: Color(0xFF171717),
                  child: Icon(Icons.image_not_supported_outlined,
                      color: Color(0xFF666666)),
                ),
              )
            else
              const ColoredBox(color: Color(0xFF171717)),
            if (rawVideo.isNotEmpty)
              const Positioned(
                  top: 7,
                  left: 7,
                  child: Icon(Icons.play_circle_fill_rounded,
                      color: Colors.white, size: 23)),
            if (post.foodPost)
              const Positioned(
                  top: 6, right: 6, child: FoodPostBadge(size: 26)),
          ],
        ),
      ),
    );
  }

  /// Published training plans by this athlete.
  Widget _planList() {
    final plans = _plans ??= TrainingPlanRepository().bySeller(_userId);
    return FutureBuilder<List<TrainingPlan>>(
      future: plans,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox(
              height: 180,
              child: Center(child: CircularProgressIndicator(color: _green)));
        }
        if (snapshot.hasError) {
          return _loadError('plans', () => setState(() => _plans = null));
        }
        final items = snapshot.data ?? const <TrainingPlan>[];
        if (items.isEmpty) {
          return _empty(widget.isSelf
              ? 'Create a plan in Train → Training plans'
              : 'No training plans yet');
        }
        return Column(
          children: items
              .map((plan) => TrainingPlanCard(
                    plan: plan,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      settings:
                          const RouteSettings(name: 'profile-training-plan'),
                      builder: (_) => TrainingPlanDetailWidget(planId: plan.id),
                    )),
                  ))
              .toList(),
        );
      },
    );
  }

  Widget _workoutList() {
    final trainingsFuture =
        _trainings ??= queryTrainingsByUserStream(_userId).first;
    return FutureBuilder<List<UserTrainingsRecord>>(
      future: trainingsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox(
              height: 180,
              child: Center(child: CircularProgressIndicator(color: _green)));
        }
        if (snapshot.hasError) {
          return _loadError(
              'workouts', () => setState(() => _trainings = null));
        }
        final trainings = snapshot.data ?? const <UserTrainingsRecord>[];
        if (trainings.isEmpty) return _empty('No workouts yet');
        return Column(
          children: [
            for (final training in trainings) _workoutCard(training),
          ],
        );
      },
    );
  }

  Widget _workoutCard(UserTrainingsRecord training) {
    final cover = functions.bunnyCDNImagePath(training.trainingBackgroundImage);
    return InkWell(
      key: Key('profile-workout-${training.reference.id}'),
      onTap: () async {
        final value = await TrainingRepository().get(training.reference.id);
        if (value != null && mounted) {
          await showGymFeedEventDetails(context, value);
        }
      },
      child: Container(
        height: 154,
        margin: const EdgeInsets.only(bottom: 13),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xFF151515),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFF2B2B2B)),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (cover.isNotEmpty)
              CachedNetworkImage(imageUrl: cover, fit: BoxFit.cover),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x22000000), Color(0xEF080808)],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xD9173A25),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          training.trainingCategory.isEmpty
                              ? 'Workout'
                              : training.trainingCategory,
                          style: const TextStyle(
                              color: _green,
                              fontSize: 12,
                              fontWeight: FontWeight.w700),
                        ),
                      ),
                      const Spacer(),
                      const Icon(Icons.chevron_right_rounded,
                          color: Colors.white),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    training.trainingTitle.isEmpty
                        ? 'Workout'
                        : training.trainingTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 13,
                    children: [
                      _meta(
                          Icons.calendar_today_rounded, training.trainingDate),
                      _meta(
                          Icons.schedule_rounded,
                          training.duration > 0
                              ? '${training.duration} min'
                              : training.trainingTime),
                      _meta(Icons.fitness_center_rounded,
                          training.difficultyLevel),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _meta(IconData icon, String text) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: const Color(0xFFAAAAAA), size: 14),
        const SizedBox(width: 4),
        Text(text,
            style: const TextStyle(color: Color(0xFFCCCCCC), fontSize: 12)),
      ],
    );
  }

  Widget _loadError(String section, VoidCallback onRetry) => Center(
        child: Column(
          children: [
            Text('Could not load $section.',
                style: const TextStyle(color: Color(0xFFAAAAAA))),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      );

  Widget _empty(String label) => Container(
        height: 190,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF121212),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF252525)),
        ),
        child: Text(label,
            style: const TextStyle(color: Color(0xFF888888), fontSize: 15)),
      );
}
