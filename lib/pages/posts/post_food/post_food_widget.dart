import '/flutter_flow/app_localization.dart';
import '/auth/firebase_auth/auth_util.dart';
import '/backend/backend.dart';
import '/backend/supabase/repositories/feed_recommendation_repository.dart';
import '/backend/push_notifications/push_notifications_util.dart';
import '/components/founding_badge/founding_badge.dart';
import '/components/personal_post_options/personal_post_options_widget.dart';
import '/components/post_type_badge/post_type_badge.dart';
import '/components/send_post/send_post_widget.dart';
import '/components/tagged_users/tagged_users_widget.dart';
import '/flutter_flow/flutter_flow_animations.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_toggle_icon.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/pages/posts/post_options/post_options_widget.dart';
import '/custom_code/widgets/feed_video_player.dart';
import '/custom_code/widgets/index.dart' as custom_widgets;
import '/flutter_flow/custom_functions.dart' as functions;
import '/index.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'post_food_model.dart';
export 'post_food_model.dart';

class PostFoodWidget extends StatefulWidget {
  const PostFoodWidget({
    super.key,
    this.postFood,
    this.isHomePage,
    this.onPostChanged,
  });

  final PostsRecord? postFood;
  final bool? isHomePage;
  final Future<void> Function()? onPostChanged;

  @override
  State<PostFoodWidget> createState() => _PostFoodWidgetState();
}

class _PostFoodWidgetState extends State<PostFoodWidget>
    with TickerProviderStateMixin {
  late PostFoodModel _model;
  late Future<UsersRecord> _authorFuture;
  UsersRecord? _initialAuthor;
  late bool _allowLikes;
  late bool _allowComments;
  bool _deleted = false;

  final animationsMap = <String, AnimationInfo>{};

  @override
  void setState(VoidCallback callback) {
    super.setState(callback);
    _model.onUpdate();
  }

  @override
  void initState() {
    super.initState();
    _model = createModel(context, () => PostFoodModel());
    _readPermissionState();
    _prepareAuthor();

    animationsMap.addAll({
      'iconOnActionTriggerAnimation': AnimationInfo(
        trigger: AnimationTrigger.onActionTrigger,
        applyInitialState: true,
        effectsBuilder: () => [
          VisibilityEffect(duration: 1.ms),
          ScaleEffect(
            curve: Curves.elasticOut,
            delay: 0.0.ms,
            duration: 600.0.ms,
            begin: Offset(0.2, 0.2),
            end: Offset(1.0, 1.0),
          ),
          ScaleEffect(
            curve: Curves.easeOut,
            delay: 1000.0.ms,
            duration: 150.0.ms,
            begin: Offset(1.0, 1.0),
            end: Offset(0.0, 0.0),
          ),
        ],
      ),
      'toggleIconOnPageLoadAnimation': AnimationInfo(
        trigger: AnimationTrigger.onPageLoad,
        effectsBuilder: () => [
          ScaleEffect(
            curve: Curves.elasticOut,
            delay: 0.0.ms,
            duration: 600.0.ms,
            begin: Offset(0.2, 0.2),
            end: Offset(1.0, 1.0),
          ),
        ],
      ),
      'iconOnPageLoadAnimation': AnimationInfo(
        trigger: AnimationTrigger.onPageLoad,
        effectsBuilder: () => [
          ScaleEffect(
            curve: Curves.elasticOut,
            delay: 0.0.ms,
            duration: 600.0.ms,
            begin: Offset(0.2, 0.2),
            end: Offset(1.0, 1.0),
          ),
        ],
      ),
    });
    setupAnimations(
      animationsMap.values.where((anim) =>
          anim.trigger == AnimationTrigger.onActionTrigger ||
          !anim.applyInitialState),
      this,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) => safeSetState(() {}));
  }

  @override
  void didUpdateWidget(covariant PostFoodWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.postFood?.reference.id != widget.postFood?.reference.id ||
        oldWidget.postFood?.allowLikes != widget.postFood?.allowLikes ||
        oldWidget.postFood?.allowComments != widget.postFood?.allowComments ||
        oldWidget.postFood?.deleted != widget.postFood?.deleted) {
      _readPermissionState();
    }
    if (oldWidget.postFood?.postUser?.id != widget.postFood?.postUser?.id) {
      _prepareAuthor();
    }
  }

  void _readPermissionState() {
    _allowLikes =
        !widget.postFood!.hasAllowLikes() || widget.postFood!.allowLikes;
    _allowComments =
        !widget.postFood!.hasAllowComments() || widget.postFood!.allowComments;
    _deleted = widget.postFood?.deleted ?? false;
  }

  Future<void> _applyOwnerAction(PersonalPostOptionsResult? result) async {
    if (result == null || !mounted) return;
    if (result.editRequested) {
      await context.pushNamed(
        EditPostWidget.routeName,
        queryParameters: {
          'post': serializeParam(widget.postFood, ParamType.Document),
        }.withoutNulls,
        extra: <String, dynamic>{'post': widget.postFood},
      );
      await widget.onPostChanged?.call();
      return;
    }
    setState(() {
      if (result.allowLikes != null) _allowLikes = result.allowLikes!;
      if (result.allowComments != null) {
        _allowComments = result.allowComments!;
      }
      if (result.deleted) _deleted = true;
    });
    await widget.onPostChanged?.call();
    if (result.deleted && mounted && widget.isHomePage == false) {
      context.pop();
    }
  }

  void _prepareAuthor() {
    final post = widget.postFood!;
    _initialAuthor = post.feedAuthor;
    _authorFuture = UsersRecord.getDocumentOnce(post.postUser!);
  }

  @override
  void dispose() {
    _model.maybeDispose();

    super.dispose();
  }

  void _openAuthorProfile(UsersRecord author) {
    if (author.reference == currentUserReference) {
      context.pushNamed(ProfileWidget.routeName);
      return;
    }
    context.pushNamed(
      ProfileOtherWidget.routeName,
      queryParameters: {
        'username': serializeParam(author.username, ParamType.String),
      }.withoutNulls,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_deleted) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(0.0, 0.0, 0.0, 25.0),
      child: FutureBuilder<UsersRecord>(
        initialData: _initialAuthor,
        future: _authorFuture,
        builder: (context, snapshot) {
          // Customize what your widget looks like when it's loading.
          if (!snapshot.hasData) {
            return Center(
              child: SizedBox(
                width: 12.0,
                height: 12.0,
                child: CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(
                    Colors.white,
                  ),
                ),
              ),
            );
          }

          final columnUsersRecord = snapshot.data!;

          return SingleChildScrollView(
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.max,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding:
                      EdgeInsetsDirectional.fromSTEB(15.0, 0.0, 15.0, 10.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.max,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      InkWell(
                        splashColor: Colors.transparent,
                        focusColor: Colors.transparent,
                        hoverColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                        onTap: () async {
                          _openAuthorProfile(columnUsersRecord);
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.max,
                          children: [
                            InkWell(
                              splashColor: Colors.transparent,
                              focusColor: Colors.transparent,
                              hoverColor: Colors.transparent,
                              highlightColor: Colors.transparent,
                              onTap: () async {
                                _openAuthorProfile(columnUsersRecord);
                              },
                              child: Container(
                                width: 35.0,
                                height: 35.0,
                                decoration: BoxDecoration(
                                  color: FlutterFlowTheme.of(context)
                                      .secondaryBackground,
                                  image: DecorationImage(
                                    fit: BoxFit.cover,
                                    image: Image.network(
                                      functions.bunnyCDNImagePath(
                                          valueOrDefault<String>(
                                        columnUsersRecord.photoUrl,
                                        'https://upload.wikimedia.org/wikipedia/commons/a/ac/Default_pfp.jpg',
                                      )),
                                    ).image,
                                  ),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Color(0xFFDADADA),
                                    width: 0.5,
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsetsDirectional.fromSTEB(
                                  12.0, 0.0, 0.0, 0.0),
                              child: Column(
                                mainAxisSize: MainAxisSize.max,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  InkWell(
                                    splashColor: Colors.transparent,
                                    focusColor: Colors.transparent,
                                    hoverColor: Colors.transparent,
                                    highlightColor: Colors.transparent,
                                    onTap: () async {
                                      _openAuthorProfile(columnUsersRecord);
                                    },
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          valueOrDefault<String>(
                                            columnUsersRecord.username,
                                            'user',
                                          ),
                                          style: FlutterFlowTheme.of(context)
                                              .bodyMedium
                                              .override(
                                                fontFamily: 'Poppins',
                                                fontSize:
                                                    MediaQuery.sizeOf(context)
                                                                .width <
                                                            768.0
                                                        ? 15.0
                                                        : 20.0,
                                                letterSpacing: 0.0,
                                              ),
                                        ),
                                        FoundingBadge(
                                          userId:
                                              widget.postFood?.postUser?.id ??
                                                  '',
                                          compact: true,
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (widget.postFood?.location != null &&
                                      widget.postFood?.location != '')
                                    InkWell(
                                      key: const Key('food-post-location-link'),
                                      onTap: () => launchURL(
                                        'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(widget.postFood!.location)}',
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.location_on_outlined,
                                              color: Color(0xFF15E47B),
                                              size: 14),
                                          const SizedBox(width: 3),
                                          Flexible(
                                            child: Text(
                                              widget.postFood!.location,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: FlutterFlowTheme.of(
                                                      context)
                                                  .bodyMedium
                                                  .override(
                                                    fontFamily: 'Poppins',
                                                    color:
                                                        const Color(0xFF15E47B),
                                                    fontSize: MediaQuery.sizeOf(
                                                                    context)
                                                                .width <
                                                            768.0
                                                        ? 13.0
                                                        : 17.0,
                                                    letterSpacing: 0.0,
                                                    fontWeight:
                                                        FontWeight.normal,
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const FoodPostBadge(size: 28.0),
                          const SizedBox(width: 10.0),
                          InkWell(
                            splashColor: Colors.transparent,
                            focusColor: Colors.transparent,
                            hoverColor: Colors.transparent,
                            highlightColor: Colors.transparent,
                            onTap: () async {
                              if (widget.postFood?.postUser ==
                                  currentUserReference) {
                                final result = await showModalBottomSheet<
                                    PersonalPostOptionsResult>(
                                  isScrollControlled: true,
                                  backgroundColor: Colors.transparent,
                                  barrierColor: Color(0x00000000),
                                  context: context,
                                  builder: (context) {
                                    return Padding(
                                      padding: MediaQuery.viewInsetsOf(context),
                                      child: PersonalPostOptionsWidget(
                                        post: widget.postFood,
                                      ),
                                    );
                                  },
                                );
                                await _applyOwnerAction(result);
                              } else {
                                await showModalBottomSheet(
                                  isScrollControlled: true,
                                  backgroundColor: Colors.transparent,
                                  barrierColor: Color(0x00000000),
                                  context: context,
                                  builder: (context) {
                                    return Padding(
                                      padding: MediaQuery.viewInsetsOf(context),
                                      child: PostOptionsWidget(
                                        post: widget.postFood,
                                      ),
                                    );
                                  },
                                ).then((value) => safeSetState(() {}));
                              }
                            },
                            child: Icon(
                              FFIcons.kmore,
                              color: FlutterFlowTheme.of(context).tertiary,
                              size: 24.0,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Container(
                  width: double.infinity,
                  height: 0.5,
                  decoration: BoxDecoration(
                    color: FlutterFlowTheme.of(context).secondary,
                  ),
                ),
                Stack(
                  children: [
                    Align(
                      alignment: AlignmentDirectional(0.0, 0.0),
                      child: Container(
                        width: MediaQuery.sizeOf(context).width * 0.95,
                        height: 350.0,
                        child: Stack(
                          alignment: AlignmentDirectional(0.0, 0.0),
                          children: [
                            Stack(
                              children: [
                                InkWell(
                                  splashColor: Colors.transparent,
                                  focusColor: Colors.transparent,
                                  hoverColor: Colors.transparent,
                                  highlightColor: Colors.transparent,
                                  onTap: () async {
                                    if (widget.isHomePage == true) {
                                      context.pushNamed(
                                        PostDetailsWidget.routeName,
                                        queryParameters: {
                                          'post': serializeParam(
                                            widget.postFood?.reference,
                                            ParamType.DocumentReference,
                                          ),
                                        }.withoutNulls,
                                      );
                                    }
                                  },
                                  onDoubleTap: () async {
                                    if (_allowLikes) {
                                      if (widget.postFood!.likes
                                          .contains(currentUserReference)) {
                                        await widget.postFood!.reference
                                            .update({
                                          ...mapToFirestore(
                                            {
                                              'likes': FieldValue.arrayRemove([
                                                columnUsersRecord.reference
                                              ]),
                                            },
                                          ),
                                        });
                                      } else {
                                        if (animationsMap[
                                                'iconOnActionTriggerAnimation'] !=
                                            null) {
                                          animationsMap[
                                                  'iconOnActionTriggerAnimation']!
                                              .controller
                                              .forward(from: 0.0);
                                        }

                                        await widget.postFood!.reference
                                            .update({
                                          ...mapToFirestore(
                                            {
                                              'likes': FieldValue.arrayUnion(
                                                  [currentUserReference]),
                                            },
                                          ),
                                        });
                                        HapticFeedback.lightImpact();
                                        if (widget.postFood?.postUser !=
                                            currentUserReference) {
                                          var notificationsRecordReference =
                                              NotificationsRecord.createDoc(
                                                  columnUsersRecord.reference);
                                          await notificationsRecordReference
                                              .set(
                                                  createNotificationsRecordData(
                                            notificationType: 'Post_Like',
                                            userRef: currentUserReference,
                                            postRef: widget.postFood?.reference,
                                            timeCreated: getCurrentTimestamp,
                                          ));
                                          _model.notificationCopy =
                                              NotificationsRecord.getDocumentFromData(
                                                  createNotificationsRecordData(
                                                    notificationType:
                                                        'Post_Like',
                                                    userRef:
                                                        currentUserReference,
                                                    postRef: widget
                                                        .postFood?.reference,
                                                    timeCreated:
                                                        getCurrentTimestamp,
                                                  ),
                                                  notificationsRecordReference);

                                          await columnUsersRecord.reference
                                              .update({
                                            ...mapToFirestore(
                                              {
                                                'unreadNotifications':
                                                    FieldValue.arrayUnion([
                                                  _model.notificationCopy
                                                      ?.reference
                                                ]),
                                              },
                                            ),
                                          });
                                          triggerPushNotification(
                                            notificationTitle: 'GymFeed',
                                            notificationText:
                                                '${valueOrDefault(currentUserDocument?.username, '')} liked your photo.',
                                            notificationImageUrl:
                                                widget.postFood?.postPhoto,
                                            notificationSound: 'default',
                                            userRefs: [
                                              columnUsersRecord.reference
                                            ],
                                            initialPageName: 'PostDetails',
                                            parameterData: {
                                              'post':
                                                  widget.postFood?.reference,
                                            },
                                          );
                                        }
                                      }
                                    }

                                    safeSetState(() {});
                                  },
                                  child: Container(
                                    width: double.infinity,
                                    height: 350.0,
                                    decoration: BoxDecoration(
                                      color: FlutterFlowTheme.of(context)
                                          .secondaryBackground,
                                      borderRadius: BorderRadius.only(
                                        bottomLeft: Radius.circular(20.0),
                                        bottomRight: Radius.circular(20.0),
                                        topLeft: Radius.circular(20.0),
                                        topRight: Radius.circular(20.0),
                                      ),
                                    ),
                                    child: Visibility(
                                      visible:
                                          widget.postFood?.postPhoto != null &&
                                              widget.postFood?.postPhoto != '',
                                      child: Align(
                                        alignment:
                                            AlignmentDirectional(0.0, 0.0),
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(20.0),
                                          child: Image.network(
                                            functions.bunnyCDNImagePath(
                                                widget.postFood!.postPhoto),
                                            width: double.infinity,
                                            height: 350.0,
                                            fit: BoxFit.contain,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (widget.postFood?.postVideo != null &&
                                    widget.postFood?.postVideo != '')
                                  Align(
                                    alignment: AlignmentDirectional(0.0, 0.0),
                                    child: SizedBox(
                                      width: MediaQuery.sizeOf(context).width *
                                          1.0,
                                      height: 350.0,
                                      child: FeedVideoPlayer(
                                        onWatch: widget.isHomePage == true
                                            ? recommendationWatch(
                                                postId: widget.postFood!.reference.id)
                                            : null,
                                        videoUrl: functions.bunnyCDNVideoPath(
                                            widget.postFood!.postVideo),
                                        thumbnailUrl: widget.postFood!
                                                .videoThumbnail.isNotEmpty
                                            ? functions.bunnyCDNImagePath(
                                                widget.postFood!.videoThumbnail)
                                            : null,
                                        borderRadius: 20.0,
                                        onTap: widget.isHomePage == true
                                            ? () => context.pushNamed(
                                                  PostDetailsWidget.routeName,
                                                  queryParameters: {
                                                    'post': serializeParam(
                                                      widget
                                                          .postFood?.reference,
                                                      ParamType
                                                          .DocumentReference,
                                                    ),
                                                  }.withoutNulls,
                                                )
                                            : null,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            Align(
                              alignment: AlignmentDirectional(0.0, 0.0),
                              child: Icon(
                                Icons.favorite_rounded,
                                color: FlutterFlowTheme.of(context).primary,
                                size: 120.0,
                              ).animateOnActionTrigger(
                                animationsMap['iconOnActionTriggerAnimation']!,
                              ),
                            ),
                            if ((widget.postFood?.callToActionEnabled ??
                                    false) &&
                                (widget.postFood?.callToActionLink.isNotEmpty ??
                                    false))
                              Align(
                                alignment: AlignmentDirectional(0.0, 1.0),
                                child: InkWell(
                                  splashColor: Colors.transparent,
                                  focusColor: Colors.transparent,
                                  hoverColor: Colors.transparent,
                                  highlightColor: Colors.transparent,
                                  onTap: () async {
                                    await launchURL(
                                        widget.postFood!.callToActionLink);
                                  },
                                  child: Container(
                                    width: double.infinity,
                                    height: 50.0,
                                    decoration: BoxDecoration(
                                      color:
                                          FlutterFlowTheme.of(context).primary,
                                      borderRadius: BorderRadius.only(
                                        bottomLeft: Radius.circular(20.0),
                                        bottomRight: Radius.circular(20.0),
                                        topLeft: Radius.circular(0.0),
                                        topRight: Radius.circular(0.0),
                                      ),
                                    ),
                                    child: Align(
                                      alignment: AlignmentDirectional(0.0, 0.0),
                                      child: Padding(
                                        padding: EdgeInsetsDirectional.fromSTEB(
                                            15.0, 0.0, 15.0, 0.0),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.max,
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              valueOrDefault<String>(
                                                widget
                                                    .postFood?.callToActionText,
                                                'Learn More',
                                              ),
                                              style:
                                                  FlutterFlowTheme.of(context)
                                                      .bodyMedium
                                                      .override(
                                                        fontFamily: 'Poppins',
                                                        color: Colors.white,
                                                        fontSize: MediaQuery.sizeOf(
                                                                        context)
                                                                    .width <
                                                                768.0
                                                            ? 15.0
                                                            : 20.0,
                                                        letterSpacing: 0.0,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                      ),
                                            ),
                                            Icon(
                                              FFIcons.karrowRight,
                                              color: Colors.white,
                                              size: 24.0,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (widget.postFood!.taggedUsers.length > 0)
                              Align(
                                alignment: AlignmentDirectional(1.0, -1.0),
                                child: Padding(
                                  padding: EdgeInsetsDirectional.fromSTEB(
                                      0.0, 12.0, 12.0, 0.0),
                                  child: InkWell(
                                    splashColor: Colors.transparent,
                                    focusColor: Colors.transparent,
                                    hoverColor: Colors.transparent,
                                    highlightColor: Colors.transparent,
                                    onTap: () async {
                                      await showModalBottomSheet(
                                        isScrollControlled: true,
                                        backgroundColor: Colors.transparent,
                                        barrierColor: Color(0x00000000),
                                        context: context,
                                        builder: (context) {
                                          return Padding(
                                            padding: MediaQuery.viewInsetsOf(
                                                context),
                                            child: TaggedUsersWidget(
                                              post: widget.postFood,
                                            ),
                                          );
                                        },
                                      ).then((value) => safeSetState(() {}));
                                    },
                                    child: Container(
                                      width: 30.0,
                                      height: 30.0,
                                      decoration: BoxDecoration(
                                        color: Color(0x80000000),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Align(
                                        alignment:
                                            AlignmentDirectional(0.0, 0.0),
                                        child: Icon(
                                          Icons.person_rounded,
                                          color: Colors.white,
                                          size: 16.0,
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
                  ],
                ),
                if (widget.isHomePage == false)
                  Padding(
                    padding:
                        EdgeInsetsDirectional.fromSTEB(15.0, 12.0, 15.0, 12.0),
                    child: Row(
                      mainAxisSize: MainAxisSize.max,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.max,
                          mainAxisAlignment: MainAxisAlignment.start,
                          children: [
                            if (_allowLikes)
                              Padding(
                                padding: EdgeInsetsDirectional.fromSTEB(
                                    0.0, 0.0, 5.0, 5.0),
                                child: StreamBuilder<PostsRecord>(
                                  stream: PostsRecord.getDocument(
                                      widget.postFood!.reference),
                                  builder: (context, snapshot) {
                                    // Customize what your widget looks like when it's loading.
                                    if (!snapshot.hasData) {
                                      return Center(
                                        child: SizedBox(
                                          width: 12.0,
                                          height: 12.0,
                                          child: CircularProgressIndicator(
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                              Colors.white,
                                            ),
                                          ),
                                        ),
                                      );
                                    }

                                    final toggleIconPostsRecord =
                                        snapshot.data!;

                                    return ToggleIcon(
                                      onPressed: () async {
                                        final likesElement =
                                            currentUserReference;
                                        final likesUpdate =
                                            toggleIconPostsRecord.likes
                                                    .contains(likesElement)
                                                ? FieldValue.arrayRemove(
                                                    [likesElement])
                                                : FieldValue.arrayUnion(
                                                    [likesElement]);
                                        await toggleIconPostsRecord.reference
                                            .update({
                                          ...mapToFirestore(
                                            {
                                              'likes': likesUpdate,
                                            },
                                          ),
                                        });

                                        var notificationsRecordReference =
                                            NotificationsRecord.createDoc(
                                                columnUsersRecord.reference);
                                        await notificationsRecordReference
                                            .set(createNotificationsRecordData(
                                          notificationType: 'Post_Like',
                                          userRef: currentUserReference,
                                          postRef: widget.postFood?.reference,
                                          timeCreated: getCurrentTimestamp,
                                        ));
                                        _model.notification1Copy =
                                            NotificationsRecord.getDocumentFromData(
                                                createNotificationsRecordData(
                                                  notificationType: 'Post_Like',
                                                  userRef: currentUserReference,
                                                  postRef: widget
                                                      .postFood?.reference,
                                                  timeCreated:
                                                      getCurrentTimestamp,
                                                ),
                                                notificationsRecordReference);

                                        await columnUsersRecord.reference
                                            .update({
                                          ...mapToFirestore(
                                            {
                                              'unreadNotifications':
                                                  FieldValue.arrayUnion([
                                                _model.notification1Copy
                                                    ?.reference
                                              ]),
                                            },
                                          ),
                                        });
                                        triggerPushNotification(
                                          notificationTitle: 'GymFeed',
                                          notificationText:
                                              '${valueOrDefault(currentUserDocument?.username, '')} liked your photo.',
                                          notificationImageUrl:
                                              widget.postFood?.postPhoto,
                                          notificationSound: 'default',
                                          userRefs: [
                                            columnUsersRecord.reference
                                          ],
                                          initialPageName: 'PostDetails',
                                          parameterData: {
                                            'post': widget.postFood?.reference,
                                          },
                                        );

                                        safeSetState(() {});
                                      },
                                      value: toggleIconPostsRecord.likes
                                          .contains(currentUserReference),
                                      onIcon: Icon(
                                        FFIcons.kheart1,
                                        color: FlutterFlowTheme.of(context)
                                            .primary,
                                        size: MediaQuery.sizeOf(context).width <
                                                768.0
                                            ? 28.0
                                            : 38.0,
                                      ),
                                      offIcon: Icon(
                                        FFIcons.kheart,
                                        color: FlutterFlowTheme.of(context)
                                            .tertiary,
                                        size: MediaQuery.sizeOf(context).width <
                                                768.0
                                            ? 28.0
                                            : 38.0,
                                      ),
                                    ).animateOnPageLoad(animationsMap[
                                        'toggleIconOnPageLoadAnimation']!);
                                  },
                                ),
                              ),
                            if (_allowComments)
                              Padding(
                                padding: EdgeInsetsDirectional.fromSTEB(
                                    0.0, 0.0, 16.0, 0.0),
                                child: InkWell(
                                  splashColor: Colors.transparent,
                                  focusColor: Colors.transparent,
                                  hoverColor: Colors.transparent,
                                  highlightColor: Colors.transparent,
                                  onTap: () async {
                                    context.pushNamed(
                                      CommentsWidget.routeName,
                                      queryParameters: {
                                        'post': serializeParam(
                                          widget.postFood?.reference,
                                          ParamType.DocumentReference,
                                        ),
                                      }.withoutNulls,
                                    );
                                  },
                                  child: Icon(
                                    FFIcons.kcomment,
                                    color:
                                        FlutterFlowTheme.of(context).tertiary,
                                    size: 26.0,
                                  ),
                                ),
                              ),
                            InkWell(
                              splashColor: Colors.transparent,
                              focusColor: Colors.transparent,
                              hoverColor: Colors.transparent,
                              highlightColor: Colors.transparent,
                              onTap: () async {
                                await showModalBottomSheet(
                                  isScrollControlled: true,
                                  backgroundColor: Colors.transparent,
                                  barrierColor: Color(0x00000000),
                                  context: context,
                                  builder: (context) {
                                    return Padding(
                                      padding: MediaQuery.viewInsetsOf(context),
                                      child: SendPostWidget(
                                        post: widget.postFood?.reference,
                                      ),
                                    );
                                  },
                                ).then((value) => safeSetState(() {}));
                              },
                              child: Icon(
                                FFIcons.kshare,
                                color: FlutterFlowTheme.of(context).tertiary,
                                size: 26.0,
                              ),
                            ),
                          ],
                        ),
                        StreamBuilder<List<BookmarksRecord>>(
                          stream: queryBookmarksRecord(
                            parent: currentUserReference,
                            singleRecord: true,
                          ),
                          builder: (context, snapshot) {
                            // Customize what your widget looks like when it's loading.
                            if (!snapshot.hasData) {
                              return Center(
                                child: SizedBox(
                                  width: 12.0,
                                  height: 12.0,
                                  child: CircularProgressIndicator(
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      Colors.white,
                                    ),
                                  ),
                                ),
                              );
                            }
                            List<BookmarksRecord> stackBookmarksRecordList =
                                snapshot.data!;
                            final stackBookmarksRecord =
                                stackBookmarksRecordList.isNotEmpty
                                    ? stackBookmarksRecordList.first
                                    : null;

                            return Stack(
                              children: [
                                if (!stackBookmarksRecord!.foodPostRef
                                    .contains(widget.postFood?.reference))
                                  InkWell(
                                    splashColor: Colors.transparent,
                                    focusColor: Colors.transparent,
                                    hoverColor: Colors.transparent,
                                    highlightColor: Colors.transparent,
                                    onTap: () async {
                                      await stackBookmarksRecord.reference
                                          .update({
                                        ...mapToFirestore(
                                          {
                                            'foodPostRef':
                                                FieldValue.arrayUnion([
                                              widget.postFood?.reference
                                            ]),
                                          },
                                        ),
                                      });
                                      HapticFeedback.selectionClick();
                                    },
                                    child: Icon(
                                      FFIcons.kbookmark,
                                      color:
                                          FlutterFlowTheme.of(context).tertiary,
                                      size: 24.0,
                                    ),
                                  ),
                                if (stackBookmarksRecord.foodPostRef
                                    .contains(widget.postFood?.reference))
                                  InkWell(
                                    splashColor: Colors.transparent,
                                    focusColor: Colors.transparent,
                                    hoverColor: Colors.transparent,
                                    highlightColor: Colors.transparent,
                                    onTap: () async {
                                      await stackBookmarksRecord.reference
                                          .update({
                                        ...mapToFirestore(
                                          {
                                            'foodPostRef':
                                                FieldValue.arrayUnion([
                                              widget.postFood?.reference
                                            ]),
                                          },
                                        ),
                                      });
                                    },
                                    child: Icon(
                                      FFIcons.kbookmark1,
                                      color:
                                          FlutterFlowTheme.of(context).primary,
                                      size: 24.0,
                                    ),
                                  ).animateOnPageLoad(animationsMap[
                                      'iconOnPageLoadAnimation']!),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                if (_allowLikes && (widget.isHomePage == false))
                  Padding(
                    padding:
                        EdgeInsetsDirectional.fromSTEB(15.0, 0.0, 15.0, 13.0),
                    child: Row(
                      mainAxisSize: MainAxisSize.max,
                      children: [
                        if (widget.postFood!.likes.length > 1)
                          Expanded(
                            child: FutureBuilder<UsersRecord>(
                              future: UsersRecord.getDocumentOnce(
                                  functions.returnUserFromLikes(
                                      widget.postFood!.likes.toList())),
                              builder: (context, snapshot) {
                                // Customize what your widget looks like when it's loading.
                                if (!snapshot.hasData) {
                                  return Center(
                                    child: SizedBox(
                                      width: 12.0,
                                      height: 12.0,
                                      child: CircularProgressIndicator(
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          Colors.white,
                                        ),
                                      ),
                                    ),
                                  );
                                }

                                final likedByUsersRecord = snapshot.data!;

                                return custom_widgets.LikedBy(
                                  width: double.infinity,
                                  height: 17.0,
                                  name: valueOrDefault<String>(
                                    likedByUsersRecord.username,
                                    'user',
                                  ),
                                  number: valueOrDefault<String>(
                                    formatNumber(
                                      functions.totalLikes(valueOrDefault<int>(
                                        widget.postFood?.likes.length,
                                        1,
                                      )),
                                      formatType: FormatType.compact,
                                    ),
                                    '0',
                                  ),
                                );
                              },
                            ),
                          ),
                        if (widget.postFood!.likes.length < 2)
                          Text(
                            '${valueOrDefault<String>(
                              formatNumber(
                                widget.postFood?.likes.length,
                                formatType: FormatType.compact,
                              ),
                              '0',
                            )}${widget.postFood?.likes.length == 1 ? ' like' : ' likes'}',
                            style: FlutterFlowTheme.of(context)
                                .bodyMedium
                                .override(
                                  fontFamily: 'Poppins',
                                  fontSize:
                                      MediaQuery.sizeOf(context).width < 768.0
                                          ? 15.0
                                          : 20.0,
                                  letterSpacing: 0.0,
                                ),
                          ),
                      ],
                    ),
                  ),
                if (widget.isHomePage == false)
                  Padding(
                    padding:
                        EdgeInsetsDirectional.fromSTEB(15.0, 0.0, 15.0, 0.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.max,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: EdgeInsetsDirectional.fromSTEB(
                              0.0, 0.0, 0.0, 8.0),
                          child: Row(
                            mainAxisSize: MainAxisSize.max,
                            children: [
                              Expanded(
                                child: RichText(
                                  textScaler: MediaQuery.of(context).textScaler,
                                  text: TextSpan(
                                    children: [
                                      TextSpan(
                                        text: columnUsersRecord.username,
                                        style: FlutterFlowTheme.of(context)
                                            .bodyMedium
                                            .override(
                                              fontFamily: 'Poppins',
                                              letterSpacing: 0.0,
                                              fontWeight: FontWeight.w600,
                                            ),
                                        mouseCursor: SystemMouseCursors.click,
                                        recognizer: TapGestureRecognizer()
                                          ..onTap = () async {
                                            if (columnUsersRecord.reference ==
                                                currentUserReference) {
                                              context.pushNamed(
                                                  ProfileWidget.routeName);
                                            } else {
                                              context.pushNamed(
                                                ProfileOtherWidget.routeName,
                                                queryParameters: {
                                                  'username': serializeParam(
                                                    columnUsersRecord.username,
                                                    ParamType.String,
                                                  ),
                                                }.withoutNulls,
                                              );
                                            }
                                          },
                                      ),
                                      TextSpan(
                                        text:
                                            FFLocalizations.of(context).getText(
                                          '6io4czbf' /*   */,
                                        ),
                                        style: TextStyle(),
                                      ),
                                      TextSpan(
                                        text: widget.postFood!.postCaption,
                                        style: TextStyle(),
                                      )
                                    ],
                                    style: FlutterFlowTheme.of(context)
                                        .bodyMedium
                                        .override(
                                          fontFamily: 'Poppins',
                                          fontSize:
                                              MediaQuery.sizeOf(context).width <
                                                      768.0
                                                  ? 15.0
                                                  : 20.0,
                                          letterSpacing: 0.0,
                                          fontWeight: FontWeight.normal,
                                        ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if ((widget.postFood?.numComments != 0) &&
                            _allowComments)
                          Row(
                            mainAxisSize: MainAxisSize.max,
                            children: [
                              if (widget.postFood!.numComments > 1)
                                StreamBuilder<List<CommentsRecord>>(
                                  stream: queryCommentsRecord(
                                    parent: widget.postFood?.reference,
                                  ),
                                  builder: (context, snapshot) {
                                    // Customize what your widget looks like when it's loading.
                                    if (!snapshot.hasData) {
                                      return Center(
                                        child: SizedBox(
                                          width: 12.0,
                                          height: 12.0,
                                          child: CircularProgressIndicator(
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                              Colors.white,
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                    final textCommentsRecordList =
                                        snapshot.data!;
                                    return InkWell(
                                      splashColor: Colors.transparent,
                                      focusColor: Colors.transparent,
                                      hoverColor: Colors.transparent,
                                      highlightColor: Colors.transparent,
                                      onTap: () async {
                                        context.pushNamed(
                                          CommentsWidget.routeName,
                                          queryParameters: {
                                            'post': serializeParam(
                                              widget.postFood?.reference,
                                              ParamType.DocumentReference,
                                            ),
                                          }.withoutNulls,
                                        );
                                      },
                                      child: Text(
                                        context.uiText(
                                            'View all {0} comments', [
                                          formatNumber(
                                              textCommentsRecordList.length,
                                              formatType: FormatType.compact)
                                        ]),
                                        style: FlutterFlowTheme.of(context)
                                            .bodyMedium
                                            .override(
                                              fontFamily: 'Poppins',
                                              color:
                                                  FlutterFlowTheme.of(context)
                                                      .secondaryText,
                                              fontSize:
                                                  MediaQuery.sizeOf(context)
                                                              .width <
                                                          768.0
                                                      ? 15.0
                                                      : 20.0,
                                              letterSpacing: 0.0,
                                              fontWeight: FontWeight.normal,
                                            ),
                                      ),
                                    );
                                  },
                                ),
                              if (widget.postFood?.numComments == 1)
                                StreamBuilder<List<CommentsRecord>>(
                                  stream: queryCommentsRecord(
                                    parent: widget.postFood?.reference,
                                  ),
                                  builder: (context, snapshot) {
                                    // Customize what your widget looks like when it's loading.
                                    if (!snapshot.hasData) {
                                      return Center(
                                        child: SizedBox(
                                          width: 12.0,
                                          height: 12.0,
                                          child: CircularProgressIndicator(
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                              Colors.white,
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                    return InkWell(
                                      splashColor: Colors.transparent,
                                      focusColor: Colors.transparent,
                                      hoverColor: Colors.transparent,
                                      highlightColor: Colors.transparent,
                                      onTap: () async {
                                        context.pushNamed(
                                          CommentsWidget.routeName,
                                          queryParameters: {
                                            'post': serializeParam(
                                              widget.postFood?.reference,
                                              ParamType.DocumentReference,
                                            ),
                                          }.withoutNulls,
                                        );
                                      },
                                      child: Text(
                                        FFLocalizations.of(context).getText(
                                          'xthfqp3u' /* View 1 comment */,
                                        ),
                                        style: FlutterFlowTheme.of(context)
                                            .bodyMedium
                                            .override(
                                              fontFamily: 'Poppins',
                                              color:
                                                  FlutterFlowTheme.of(context)
                                                      .secondaryText,
                                              fontSize:
                                                  MediaQuery.sizeOf(context)
                                                              .width <
                                                          768.0
                                                      ? 15.0
                                                      : 20.0,
                                              letterSpacing: 0.0,
                                              fontWeight: FontWeight.normal,
                                            ),
                                      ),
                                    );
                                  },
                                ),
                            ],
                          ),
                        if (_allowComments)
                          Padding(
                            padding: EdgeInsetsDirectional.fromSTEB(
                                0.0, 8.0, 0.0, 0.0),
                            child: StreamBuilder<List<CommentsRecord>>(
                              stream: queryCommentsRecord(
                                parent: widget.postFood?.reference,
                                limit: 2,
                                descending: true,
                              ),
                              builder: (context, snapshot) {
                                // Customize what your widget looks like when it's loading.
                                if (!snapshot.hasData) {
                                  return Center(
                                    child: SizedBox(
                                      width: 12.0,
                                      height: 12.0,
                                      child: CircularProgressIndicator(
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          Colors.white,
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                List<CommentsRecord> columnCommentsRecordList =
                                    snapshot.data!;

                                return InkWell(
                                  splashColor: Colors.transparent,
                                  focusColor: Colors.transparent,
                                  hoverColor: Colors.transparent,
                                  highlightColor: Colors.transparent,
                                  onTap: () async {
                                    context.pushNamed(
                                      CommentsWidget.routeName,
                                      queryParameters: {
                                        'post': serializeParam(
                                          widget.postFood?.reference,
                                          ParamType.DocumentReference,
                                        ),
                                      }.withoutNulls,
                                    );
                                  },
                                  child: Column(
                                    mainAxisSize: MainAxisSize.max,
                                    children: List.generate(
                                        columnCommentsRecordList.length,
                                        (columnIndex) {
                                      final columnCommentsRecord =
                                          columnCommentsRecordList[columnIndex];
                                      return Padding(
                                        padding: EdgeInsetsDirectional.fromSTEB(
                                            0.0, 0.0, 0.0, 8.0),
                                        child: StreamBuilder<UsersRecord>(
                                          stream: UsersRecord.getDocument(
                                              columnCommentsRecord.postUser!),
                                          builder: (context, snapshot) {
                                            // Customize what your widget looks like when it's loading.
                                            if (!snapshot.hasData) {
                                              return Center(
                                                child: SizedBox(
                                                  width: 12.0,
                                                  height: 12.0,
                                                  child:
                                                      CircularProgressIndicator(
                                                    valueColor:
                                                        AlwaysStoppedAnimation<
                                                            Color>(
                                                      Colors.white,
                                                    ),
                                                  ),
                                                ),
                                              );
                                            }

                                            final rowUsersRecord =
                                                snapshot.data!;

                                            return Row(
                                              mainAxisSize: MainAxisSize.max,
                                              children: [
                                                Expanded(
                                                  child: RichText(
                                                    textScaler:
                                                        MediaQuery.of(context)
                                                            .textScaler,
                                                    text: TextSpan(
                                                      children: [
                                                        TextSpan(
                                                          text: rowUsersRecord
                                                              .username,
                                                          style: FlutterFlowTheme
                                                                  .of(context)
                                                              .bodyMedium
                                                              .override(
                                                                fontFamily:
                                                                    'Poppins',
                                                                letterSpacing:
                                                                    0.0,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                          mouseCursor:
                                                              SystemMouseCursors
                                                                  .click,
                                                          recognizer:
                                                              TapGestureRecognizer()
                                                                ..onTap =
                                                                    () async {
                                                                  if (rowUsersRecord
                                                                          .reference ==
                                                                      currentUserReference) {
                                                                    context.pushNamed(
                                                                        ProfileWidget
                                                                            .routeName);
                                                                  } else {
                                                                    context
                                                                        .pushNamed(
                                                                      ProfileOtherWidget
                                                                          .routeName,
                                                                      queryParameters:
                                                                          {
                                                                        'username':
                                                                            serializeParam(
                                                                          rowUsersRecord
                                                                              .username,
                                                                          ParamType
                                                                              .String,
                                                                        ),
                                                                      }.withoutNulls,
                                                                    );
                                                                  }
                                                                },
                                                        ),
                                                        TextSpan(
                                                          text: FFLocalizations
                                                                  .of(context)
                                                              .getText(
                                                            '961cy50r' /*   */,
                                                          ),
                                                          style: TextStyle(),
                                                        ),
                                                        TextSpan(
                                                          text:
                                                              columnCommentsRecord
                                                                  .comment,
                                                          style: TextStyle(),
                                                        )
                                                      ],
                                                      style:
                                                          FlutterFlowTheme.of(
                                                                  context)
                                                              .bodyMedium
                                                              .override(
                                                                fontFamily:
                                                                    'Poppins',
                                                                fontSize:
                                                                    MediaQuery.sizeOf(context).width <
                                                                            768.0
                                                                        ? 15.0
                                                                        : 20.0,
                                                                letterSpacing:
                                                                    0.0,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .normal,
                                                              ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                                      );
                                    }),
                                  ),
                                );
                              },
                            ),
                          ),
                        if (_allowComments)
                          Padding(
                            padding: EdgeInsetsDirectional.fromSTEB(
                                0.0, 8.0, 0.0, 0.0),
                            child: InkWell(
                              splashColor: Colors.transparent,
                              focusColor: Colors.transparent,
                              hoverColor: Colors.transparent,
                              highlightColor: Colors.transparent,
                              onTap: () async {
                                if (_allowComments) {
                                  context.pushNamed(
                                    CommentsWidget.routeName,
                                    queryParameters: {
                                      'post': serializeParam(
                                        widget.postFood?.reference,
                                        ParamType.DocumentReference,
                                      ),
                                    }.withoutNulls,
                                  );
                                }
                              },
                              child: Row(
                                mainAxisSize: MainAxisSize.max,
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.max,
                                    children: [
                                      AuthUserStreamWidget(
                                        builder: (context) => Container(
                                          width: 25.0,
                                          height: 25.0,
                                          decoration: BoxDecoration(
                                            color: FlutterFlowTheme.of(context)
                                                .secondaryBackground,
                                            image: DecorationImage(
                                              fit: BoxFit.cover,
                                              image: Image.network(
                                                valueOrDefault<String>(
                                                  currentUserPhoto,
                                                  'https://upload.wikimedia.org/wikipedia/commons/a/ac/Default_pfp.jpg',
                                                ),
                                              ).image,
                                            ),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ),
                                      Padding(
                                        padding: EdgeInsetsDirectional.fromSTEB(
                                            10.0, 0.0, 0.0, 0.0),
                                        child: Text(
                                          FFLocalizations.of(context).getText(
                                            '8trwzgv6' /* Add a comment... */,
                                          ),
                                          style: FlutterFlowTheme.of(context)
                                              .bodyMedium
                                              .override(
                                                fontFamily: 'Poppins',
                                                color:
                                                    FlutterFlowTheme.of(context)
                                                        .secondaryText,
                                                fontSize:
                                                    MediaQuery.sizeOf(context)
                                                                .width <
                                                            768.0
                                                        ? 15.0
                                                        : 20.0,
                                                letterSpacing: 0.0,
                                                fontWeight: FontWeight.normal,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        Padding(
                          padding: EdgeInsetsDirectional.fromSTEB(
                              0.0, 8.0, 0.0, 0.0),
                          child: Text(
                            valueOrDefault<String>(
                              dateTimeFormat(
                                "relative",
                                widget.postFood?.timePosted,
                                locale:
                                    FFLocalizations.of(context).languageCode,
                              ),
                              'now',
                            ),
                            style: FlutterFlowTheme.of(context)
                                .bodyMedium
                                .override(
                                  fontFamily: 'Poppins',
                                  color: FlutterFlowTheme.of(context)
                                      .secondaryText,
                                  letterSpacing: 0.0,
                                  fontWeight: FontWeight.normal,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (widget.isHomePage == false)
                  Container(
                    width: MediaQuery.sizeOf(context).width * 1.0,
                    decoration: BoxDecoration(
                      color: FlutterFlowTheme.of(context).secondaryBackground,
                    ),
                    child: Padding(
                      padding:
                          EdgeInsetsDirectional.fromSTEB(0.0, 0.0, 0.0, 100.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.max,
                        children: [
                          Padding(
                            padding: EdgeInsetsDirectional.fromSTEB(
                                0.0, 20.0, 0.0, 0.0),
                            child: Row(
                              mainAxisSize: MainAxisSize.max,
                              children: [
                                Padding(
                                  padding: EdgeInsetsDirectional.fromSTEB(
                                      30.0, 0.0, 0.0, 0.0),
                                  child: Text(
                                    FFLocalizations.of(context).getText(
                                      '2fib5uvj' /* Informations */,
                                    ),
                                    style: FlutterFlowTheme.of(context)
                                        .bodyMedium
                                        .override(
                                          fontFamily: 'Poppins',
                                          fontSize:
                                              MediaQuery.sizeOf(context).width <
                                                      768.0
                                                  ? 15.0
                                                  : 20.0,
                                          letterSpacing: 0.0,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: EdgeInsetsDirectional.fromSTEB(
                                20.0, 10.0, 20.0, 0.0),
                            child: Row(
                              mainAxisSize: MainAxisSize.max,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  width:
                                      MediaQuery.sizeOf(context).width * 0.44,
                                  height: 120.0,
                                  decoration: BoxDecoration(
                                    color: Color(0xFF111111),
                                    borderRadius: BorderRadius.circular(10.0),
                                  ),
                                  child: Padding(
                                    padding: EdgeInsetsDirectional.fromSTEB(
                                        16.0, 16.0, 16.0, 16.0),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.max,
                                      children: [
                                        Padding(
                                          padding:
                                              EdgeInsetsDirectional.fromSTEB(
                                                  0.0, 10.0, 0.0, 0.0),
                                          child: Text(
                                            valueOrDefault<String>(
                                              widget.postFood?.cookingTime,
                                              '0',
                                            ),
                                            style: FlutterFlowTheme.of(context)
                                                .displayLarge
                                                .override(
                                                  fontFamily: 'Poppins',
                                                  fontSize:
                                                      MediaQuery.sizeOf(context)
                                                                  .width <
                                                              768.0
                                                          ? 20.0
                                                          : 35.0,
                                                  letterSpacing: 0.0,
                                                ),
                                          ),
                                        ),
                                        Text(
                                          FFLocalizations.of(context).getText(
                                            '3ihvnhfb' /* Preparation time */,
                                          ),
                                          style: FlutterFlowTheme.of(context)
                                              .labelLarge
                                              .override(
                                                fontFamily: 'Poppins',
                                                color: Color(0xFF363636),
                                                fontSize:
                                                    MediaQuery.sizeOf(context)
                                                                .width <
                                                            768.0
                                                        ? 12.0
                                                        : 18.0,
                                                letterSpacing: 0.0,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Container(
                                  width:
                                      MediaQuery.sizeOf(context).width * 0.44,
                                  height: 120.0,
                                  decoration: BoxDecoration(
                                    color: Color(0xFF111111),
                                    borderRadius: BorderRadius.circular(10.0),
                                  ),
                                  child: Padding(
                                    padding: EdgeInsetsDirectional.fromSTEB(
                                        16.0, 16.0, 16.0, 16.0),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.max,
                                      children: [
                                        Padding(
                                          padding:
                                              EdgeInsetsDirectional.fromSTEB(
                                                  0.0, 10.0, 0.0, 0.0),
                                          child: Text(
                                            valueOrDefault<String>(
                                              widget.postFood?.mealType,
                                              'Meal Type',
                                            ),
                                            style: FlutterFlowTheme.of(context)
                                                .displayLarge
                                                .override(
                                                  fontFamily: 'Poppins',
                                                  fontSize:
                                                      MediaQuery.sizeOf(context)
                                                                  .width <
                                                              768.0
                                                          ? 20.0
                                                          : 35.0,
                                                  letterSpacing: 0.0,
                                                ),
                                          ),
                                        ),
                                        Text(
                                          FFLocalizations.of(context).getText(
                                            '1lnewlq7' /* Meal type */,
                                          ),
                                          style: FlutterFlowTheme.of(context)
                                              .labelLarge
                                              .override(
                                                fontFamily: 'Poppins',
                                                color: Color(0xFF363636),
                                                fontSize:
                                                    MediaQuery.sizeOf(context)
                                                                .width <
                                                            768.0
                                                        ? 12.0
                                                        : 18.0,
                                                letterSpacing: 0.0,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: EdgeInsetsDirectional.fromSTEB(
                                0.0, 20.0, 0.0, 10.0),
                            child: Row(
                              mainAxisSize: MainAxisSize.max,
                              children: [
                                Padding(
                                  padding: EdgeInsetsDirectional.fromSTEB(
                                      30.0, 0.0, 0.0, 0.0),
                                  child: Text(
                                    FFLocalizations.of(context).getText(
                                      '39cbzkza' /* Name of the dish */,
                                    ),
                                    style: FlutterFlowTheme.of(context)
                                        .bodyMedium
                                        .override(
                                          fontFamily: 'Poppins',
                                          fontSize:
                                              MediaQuery.sizeOf(context).width <
                                                      768.0
                                                  ? 15.0
                                                  : 20.0,
                                          letterSpacing: 0.0,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            width: MediaQuery.sizeOf(context).width * 0.9,
                            decoration: BoxDecoration(
                              color: Color(0xFF111111),
                              borderRadius: BorderRadius.circular(8.0),
                              border: Border.all(
                                color: Color(0xFF111111),
                              ),
                            ),
                            child: Padding(
                              padding: EdgeInsetsDirectional.fromSTEB(
                                  16.0, 16.0, 16.0, 16.0),
                              child: Column(
                                mainAxisSize: MainAxisSize.max,
                                children: [
                                  Text(
                                    valueOrDefault<String>(
                                      widget.postFood?.postCaption,
                                      'name of the dish',
                                    ),
                                    textAlign: TextAlign.justify,
                                    style: FlutterFlowTheme.of(context)
                                        .bodyLarge
                                        .override(
                                          fontFamily: 'Poppins',
                                          fontSize: 12.0,
                                          letterSpacing: 0.0,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsetsDirectional.fromSTEB(
                                0.0, 20.0, 0.0, 0.0),
                            child: Row(
                              mainAxisSize: MainAxisSize.max,
                              children: [
                                Padding(
                                  padding: EdgeInsetsDirectional.fromSTEB(
                                      30.0, 0.0, 0.0, 10.0),
                                  child: Text(
                                    FFLocalizations.of(context).getText(
                                      'o9qcggzl' /* Nutrition Facts */,
                                    ),
                                    style: FlutterFlowTheme.of(context)
                                        .bodyMedium
                                        .override(
                                          fontFamily: 'Poppins',
                                          fontSize:
                                              MediaQuery.sizeOf(context).width <
                                                      768.0
                                                  ? 15.0
                                                  : 20.0,
                                          letterSpacing: 0.0,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            width: MediaQuery.sizeOf(context).width * 0.9,
                            decoration: BoxDecoration(
                              color: Color(0xFF111111),
                              borderRadius: BorderRadius.circular(8.0),
                              border: Border.all(
                                color: Color(0xFF111111),
                              ),
                            ),
                            child: Padding(
                              padding: EdgeInsetsDirectional.fromSTEB(
                                  16.0, 16.0, 16.0, 16.0),
                              child: Column(
                                mainAxisSize: MainAxisSize.max,
                                children: [
                                  Text(
                                    valueOrDefault<String>(
                                      widget.postFood?.nutritionFacts,
                                      'nutrition facts',
                                    ),
                                    textAlign: TextAlign.start,
                                    style: FlutterFlowTheme.of(context)
                                        .bodyLarge
                                        .override(
                                          fontFamily: 'Poppins',
                                          fontSize: 12.0,
                                          letterSpacing: 0.0,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsetsDirectional.fromSTEB(
                                0.0, 20.0, 0.0, 0.0),
                            child: Row(
                              mainAxisSize: MainAxisSize.max,
                              children: [
                                Padding(
                                  padding: EdgeInsetsDirectional.fromSTEB(
                                      30.0, 0.0, 0.0, 0.0),
                                  child: Text(
                                    FFLocalizations.of(context).getText(
                                      'ozorrep8' /* Ingredients */,
                                    ),
                                    style: FlutterFlowTheme.of(context)
                                        .bodyMedium
                                        .override(
                                          fontFamily: 'Poppins',
                                          fontSize:
                                              MediaQuery.sizeOf(context).width <
                                                      768.0
                                                  ? 15.0
                                                  : 20.0,
                                          letterSpacing: 0.0,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: EdgeInsetsDirectional.fromSTEB(
                                20.0, 10.0, 20.0, 0.0),
                            child: Row(
                              mainAxisSize: MainAxisSize.max,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  width:
                                      MediaQuery.sizeOf(context).width * 0.44,
                                  height: 120.0,
                                  decoration: BoxDecoration(
                                    color: Color(0xFF111111),
                                    borderRadius: BorderRadius.circular(10.0),
                                  ),
                                  child: Padding(
                                    padding: EdgeInsetsDirectional.fromSTEB(
                                        16.0, 16.0, 16.0, 16.0),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.max,
                                      children: [
                                        Padding(
                                          padding:
                                              EdgeInsetsDirectional.fromSTEB(
                                                  0.0, 10.0, 0.0, 0.0),
                                          child: Text(
                                            valueOrDefault<String>(
                                              formatNumber(
                                                widget.postFood?.calories,
                                                formatType: FormatType.compact,
                                              ),
                                              '0',
                                            ),
                                            style: FlutterFlowTheme.of(context)
                                                .displayLarge
                                                .override(
                                                  fontFamily: 'Poppins',
                                                  fontSize:
                                                      MediaQuery.sizeOf(context)
                                                                  .width <
                                                              768.0
                                                          ? 30.0
                                                          : 35.0,
                                                  letterSpacing: 0.0,
                                                ),
                                          ),
                                        ),
                                        Text(
                                          FFLocalizations.of(context).getText(
                                            'uwgrbx5b' /* Calroies */,
                                          ),
                                          style: FlutterFlowTheme.of(context)
                                              .labelLarge
                                              .override(
                                                fontFamily: 'Poppins',
                                                color: Color(0xFF363636),
                                                fontSize:
                                                    MediaQuery.sizeOf(context)
                                                                .width <
                                                            768.0
                                                        ? 12.0
                                                        : 18.0,
                                                letterSpacing: 0.0,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Container(
                                  width:
                                      MediaQuery.sizeOf(context).width * 0.44,
                                  height: 120.0,
                                  decoration: BoxDecoration(
                                    color: Color(0xFF111111),
                                    borderRadius: BorderRadius.circular(10.0),
                                  ),
                                  child: Padding(
                                    padding: EdgeInsetsDirectional.fromSTEB(
                                        16.0, 16.0, 16.0, 16.0),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.max,
                                      children: [
                                        Padding(
                                          padding:
                                              EdgeInsetsDirectional.fromSTEB(
                                                  0.0, 10.0, 0.0, 0.0),
                                          child: Text(
                                            valueOrDefault<String>(
                                              formatNumber(
                                                widget.postFood?.protein,
                                                formatType: FormatType.compact,
                                              ),
                                              '0',
                                            ),
                                            style: FlutterFlowTheme.of(context)
                                                .displayLarge
                                                .override(
                                                  fontFamily: 'Poppins',
                                                  fontSize:
                                                      MediaQuery.sizeOf(context)
                                                                  .width <
                                                              768.0
                                                          ? 30.0
                                                          : 35.0,
                                                  letterSpacing: 0.0,
                                                ),
                                          ),
                                        ),
                                        Text(
                                          FFLocalizations.of(context).getText(
                                            '7vz017rj' /* Protein */,
                                          ),
                                          style: FlutterFlowTheme.of(context)
                                              .labelLarge
                                              .override(
                                                fontFamily: 'Poppins',
                                                color: Color(0xFF363636),
                                                fontSize:
                                                    MediaQuery.sizeOf(context)
                                                                .width <
                                                            768.0
                                                        ? 12.0
                                                        : 18.0,
                                                letterSpacing: 0.0,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: EdgeInsetsDirectional.fromSTEB(
                                20.0, 10.0, 20.0, 0.0),
                            child: Row(
                              mainAxisSize: MainAxisSize.max,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  width:
                                      MediaQuery.sizeOf(context).width * 0.44,
                                  height: 120.0,
                                  decoration: BoxDecoration(
                                    color: Color(0xFF111111),
                                    borderRadius: BorderRadius.circular(10.0),
                                  ),
                                  child: Padding(
                                    padding: EdgeInsetsDirectional.fromSTEB(
                                        16.0, 16.0, 16.0, 16.0),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.max,
                                      children: [
                                        Padding(
                                          padding:
                                              EdgeInsetsDirectional.fromSTEB(
                                                  0.0, 10.0, 0.0, 0.0),
                                          child: Text(
                                            valueOrDefault<String>(
                                              widget.postFood?.carbs,
                                              '0',
                                            ),
                                            style: FlutterFlowTheme.of(context)
                                                .displayLarge
                                                .override(
                                                  fontFamily: 'Poppins',
                                                  fontSize:
                                                      MediaQuery.sizeOf(context)
                                                                  .width <
                                                              768.0
                                                          ? 30.0
                                                          : 35.0,
                                                  letterSpacing: 0.0,
                                                ),
                                          ),
                                        ),
                                        Text(
                                          FFLocalizations.of(context).getText(
                                            '19xqsc4j' /* Carbs */,
                                          ),
                                          style: FlutterFlowTheme.of(context)
                                              .labelLarge
                                              .override(
                                                fontFamily: 'Poppins',
                                                color: Color(0xFF363636),
                                                fontSize:
                                                    MediaQuery.sizeOf(context)
                                                                .width <
                                                            768.0
                                                        ? 12.0
                                                        : 18.0,
                                                letterSpacing: 0.0,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Container(
                                  width:
                                      MediaQuery.sizeOf(context).width * 0.44,
                                  height: 120.0,
                                  decoration: BoxDecoration(
                                    color: Color(0xFF111111),
                                    borderRadius: BorderRadius.circular(10.0),
                                  ),
                                  child: Padding(
                                    padding: EdgeInsetsDirectional.fromSTEB(
                                        16.0, 16.0, 16.0, 16.0),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.max,
                                      children: [
                                        Padding(
                                          padding:
                                              EdgeInsetsDirectional.fromSTEB(
                                                  0.0, 10.0, 0.0, 0.0),
                                          child: Text(
                                            valueOrDefault<String>(
                                              widget.postFood?.fats,
                                              '0',
                                            ),
                                            style: FlutterFlowTheme.of(context)
                                                .displayLarge
                                                .override(
                                                  fontFamily: 'Poppins',
                                                  fontSize:
                                                      MediaQuery.sizeOf(context)
                                                                  .width <
                                                              768.0
                                                          ? 30.0
                                                          : 35.0,
                                                  letterSpacing: 0.0,
                                                ),
                                          ),
                                        ),
                                        Text(
                                          FFLocalizations.of(context).getText(
                                            'm49dtge4' /* Fats */,
                                          ),
                                          style: FlutterFlowTheme.of(context)
                                              .labelLarge
                                              .override(
                                                fontFamily: 'Poppins',
                                                color: Color(0xFF363636),
                                                fontSize:
                                                    MediaQuery.sizeOf(context)
                                                                .width <
                                                            768.0
                                                        ? 12.0
                                                        : 18.0,
                                                letterSpacing: 0.0,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: EdgeInsetsDirectional.fromSTEB(
                                0.0, 20.0, 0.0, 0.0),
                            child: Row(
                              mainAxisSize: MainAxisSize.max,
                              children: [
                                Padding(
                                  padding: EdgeInsetsDirectional.fromSTEB(
                                      30.0, 0.0, 0.0, 10.0),
                                  child: Text(
                                    FFLocalizations.of(context).getText(
                                      'bgpfn8re' /* Recipe */,
                                    ),
                                    style: FlutterFlowTheme.of(context)
                                        .bodyMedium
                                        .override(
                                          fontFamily: 'Poppins',
                                          fontSize:
                                              MediaQuery.sizeOf(context).width <
                                                      768.0
                                                  ? 15.0
                                                  : 20.0,
                                          letterSpacing: 0.0,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            width: MediaQuery.sizeOf(context).width * 0.9,
                            decoration: BoxDecoration(
                              color: Color(0xFF111111),
                              borderRadius: BorderRadius.circular(8.0),
                              border: Border.all(
                                color: Color(0xFF111111),
                              ),
                            ),
                            child: Padding(
                              padding: EdgeInsetsDirectional.fromSTEB(
                                  16.0, 16.0, 16.0, 16.0),
                              child: Column(
                                mainAxisSize: MainAxisSize.max,
                                children: [
                                  Text(
                                    valueOrDefault<String>(
                                      widget.postFood?.postDescriptionFood,
                                      'Recipe',
                                    ),
                                    textAlign: TextAlign.start,
                                    style: FlutterFlowTheme.of(context)
                                        .bodyLarge
                                        .override(
                                          fontFamily: 'Poppins',
                                          fontSize: 12.0,
                                          letterSpacing: 0.0,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
