import '/custom_code/widgets/post_drafting.dart';
import '/custom_code/widgets/post_media_picker.dart';
import '/flutter_flow/app_localization.dart';
import '/backend/api_requests/api_calls.dart';
import '/backend/backend.dart';
import '/flutter_flow/flutter_flow_animations.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/custom_code/widgets/create_ui.dart';
import '/workout/schedule_training/workout_location_picker.dart';
import 'dart:async';
import '/flutter_flow/custom_functions.dart' as functions;
import '/index.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'new_post_model.dart';
export 'new_post_model.dart';

class NewPostWidget extends StatefulWidget {
  const NewPostWidget({super.key});

  static String routeName = 'NewPost';
  static String routePath = 'newPost';

  @override
  State<NewPostWidget> createState() => _NewPostWidgetState();
}

class _NewPostWidgetState extends State<NewPostWidget>
    with TickerProviderStateMixin, PostDrafting<NewPostWidget> {
  late NewPostModel _model;

  final scaffoldKey = GlobalKey<ScaffoldState>();
  late StreamSubscription<bool> _keyboardVisibilitySubscription;
  bool _isKeyboardVisible = false;

  final animationsMap = <String, AnimationInfo>{};

  @override
  void initState() {
    super.initState();
    _model = createModel(context, () => NewPostModel());
    media.addListener(() {
      // The call to action screen shows it.
      FFAppState().uploadPhoto = media.drafts
              .map((draft) => draft.item?.photoUrl ?? '')
              .where((url) => url.isNotEmpty)
              .firstOrNull ??
          '';
    });

    // On page load action.
    SchedulerBinding.instance.addPostFrameCallback((_) async {
      _model.apiResulto66 = await ImageTestCall.call(
        image: FFAppState().uploadPhoto,
      );

      if ((_model.apiResulto66?.succeeded ?? true)) {
        FFAppState().imageLabels = functions.listToString(ImageTestCall.labels(
          (_model.apiResulto66?.jsonBody ?? ''),
        )?.toList());
        FFAppState().update(() {});
      }
    });

    if (!isWeb) {
      _keyboardVisibilitySubscription =
          KeyboardVisibilityController().onChange.listen((bool visible) {
        safeSetState(() {
          _isKeyboardVisible = visible;
        });
      });
    }

    _model.textController ??= TextEditingController();
    _model.textFieldFocusNode ??= FocusNode();

    _model.switchValue1 = false;
    _model.switchValue2 = false;
    startDrafting();
    animationsMap.addAll({
      'containerOnPageLoadAnimation': AnimationInfo(
        trigger: AnimationTrigger.onPageLoad,
        effectsBuilder: () => [
          VisibilityEffect(duration: 1.ms),
          FadeEffect(
            curve: Curves.easeInOut,
            delay: 0.0.ms,
            duration: 200.0.ms,
            begin: 0.0,
            end: 1.0,
          ),
        ],
      ),
    });

    WidgetsBinding.instance.addPostFrameCallback((_) => safeSetState(() {}));
  }

  @override
  void dispose() {
    stopDrafting();
    _model.dispose();

    if (!isWeb) {
      _keyboardVisibilitySubscription.cancel();
    }
    super.dispose();
  }

  @override
  bool get draftIsFood => false;

  @override
  Map<String, TextEditingController> get draftTexts =>
      {'caption': _model.textController!};

  @override
  Map<String, dynamic> readDraftChoices() => {
        'allow_comments': !_model.switchValue2!,
        'allow_likes': !_model.switchValue1!,
        'location': _model.placePickerValue.address,
      };

  @override
  void showDraftChoices(Map<String, dynamic> fields) {
    _model.switchValue2 = fields['allow_comments'] == false;
    _model.switchValue1 = fields['allow_likes'] == false;
    _model.placePickerValue =
        FFPlace(address: (fields['location'] ?? '') as String);
  }

  @override
  void closeDrafting() => context.goNamed(FeedWidget.routeName);

  void _share() {
    if (media.isEmpty) return _say('Upload a video or image to create a post');
    shareDraft();
    closeDrafting();
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(
        context.uiText(text),
        style: GoogleFonts.getFont('Poppins',
            color: FlutterFlowTheme.of(context).secondary),
      ),
      backgroundColor: FlutterFlowTheme.of(context).primary,
    ));

  // ── Location row (uses the Google place picker, styled as a card row) ───────
  Widget _locationRow() {
    final theme = FlutterFlowTheme.of(context);
    final addr = _model.placePickerValue.address;
    final hasAddr = addr.isNotEmpty;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16.0, 6.0, 6.0, 6.0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.uiText('Location'),
                  style: theme.bodyMedium.override(
                    fontFamily: 'Poppins',
                    fontSize: 14.5,
                    letterSpacing: 0.0,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (hasAddr)
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                        0.0, 3.0, 0.0, 0.0),
                    child: Text(
                      addr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodySmall.override(
                        fontFamily: 'Poppins',
                        color: kCreateHint,
                        fontSize: 12.5,
                        letterSpacing: 0.0,
                        fontWeight: FontWeight.normal,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          TextButton.icon(
            key: const Key('post-location-picker'),
            onPressed: () async {
              final place = await showGymFeedLocationPicker(context);
              if (place != null && mounted) {
                safeSetState(() => _model.placePickerValue = place);
              }
            },
            icon: Icon(Icons.place, color: theme.primary, size: 16.0),
            label: Text(
                hasAddr ? context.uiText('Change') : context.uiText('Add')),
            style: TextButton.styleFrom(foregroundColor: theme.primary),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    context.watch<FFAppState>();
    final theme = FlutterFlowTheme.of(context);
    noteDraft();

    return PopScope(
      canPop: !hasDraftContent,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) leaveDrafting();
      },
      child: GestureDetector(
      onTap: () {
        FocusScope.of(context).unfocus();
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        key: scaffoldKey,
        backgroundColor: theme.primaryBackground,
        appBar: AppBar(
          backgroundColor: theme.secondary,
          automaticallyImplyLeading: false,
          leading: InkWell(
            splashColor: Colors.transparent,
            focusColor: Colors.transparent,
            hoverColor: Colors.transparent,
            highlightColor: Colors.transparent,
            onTap: leaveDrafting,
            child: Icon(
              Icons.close_rounded,
              color: theme.tertiary,
              size: 24.0,
            ),
          ),
          title: Text(
            context.uiText('Create post'),
            style: theme.titleMedium.override(
              fontFamily: 'Poppins',
              fontSize: 17.0,
              letterSpacing: 0.0,
              fontWeight: FontWeight.w600,
            ),
          ),
          actions: [
            Padding(
              padding:
                  const EdgeInsetsDirectional.fromSTEB(0.0, 0.0, 16.0, 0.0),
              child: InkWell(
                splashColor: Colors.transparent,
                focusColor: Colors.transparent,
                hoverColor: Colors.transparent,
                highlightColor: Colors.transparent,
                onTap: _share,
                child: Text(
                  FFLocalizations.of(context).getText(
                    'h38vk44z' /* Share */,
                  ),
                  style: theme.titleMedium.override(
                    fontFamily: 'Poppins',
                    color: theme.primary,
                    fontSize: 15.0,
                    letterSpacing: 0.0,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
          centerTitle: true,
          elevation: 0.0,
        ),
        body: SafeArea(
          top: true,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 32.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (drafts.isNotEmpty && !hasDraftContent) ...[
                  PostDraftsRow(
                    drafts: drafts,
                    onOpen: openDraft,
                    onDelete: deleteDraft,
                  ),
                  const SizedBox(height: 18.0),
                ],
                createSectionLabel(context, 'Add media'),
                PostMediaPicker(controller: media),
                const SizedBox(height: 18.0),
                // ── Caption ──────────────────────────────────────────────────
                createCard(
                  context,
                  child: Padding(
                    padding: const EdgeInsets.all(14.0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _model.textController,
                            focusNode: _model.textFieldFocusNode,
                            autofocus: false,
                            textCapitalization: TextCapitalization.sentences,
                            minLines: 3,
                            maxLines: 5,
                            keyboardType: TextInputType.multiline,
                            cursorColor: theme.primary,
                            style: theme.bodyMedium.override(
                              fontFamily: 'Poppins',
                              fontSize: 14.0,
                              letterSpacing: 0.0,
                              fontWeight: FontWeight.normal,
                              lineHeight: 1.5,
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: FFLocalizations.of(context).getText(
                                'gfmx68cs' /* Write a caption... */,
                              ),
                              hintStyle: theme.bodyMedium.override(
                                fontFamily: 'Poppins',
                                color: kCreateHint,
                                fontSize: 14.0,
                                letterSpacing: 0.0,
                                fontWeight: FontWeight.normal,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              errorBorder: InputBorder.none,
                              focusedErrorBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                  vertical: 6.0, horizontal: 0.0),
                            ),
                            validator: _model.textControllerValidator
                                .asValidator(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16.0),
                // ── Tag people / call to action / location ───────────────────
                createCard(
                  context,
                  child: Column(
                    children: [
                      createChoiceRow(
                        context,
                        label: 'Tag people',
                        value: 'None',
                        onTap: () async {
                          context.pushNamed(
                            TagUsersWidget.routeName,
                            extra: <String, dynamic>{
                              kTransitionInfoKey: TransitionInfo(
                                hasTransition: true,
                                transitionType: PageTransitionType.bottomToTop,
                              ),
                            },
                          );
                        },
                      ),
                      createInnerDivider(),
                      if (FFAppState().calltoactionenabled)
                        createChoiceRow(
                          context,
                          label: FFAppState().calltoactiontext.isEmpty
                              ? 'Call to action'
                              : FFAppState().calltoactiontext,
                          subtitle:
                              FFAppState().calltoactionurl.maybeHandleOverflow(
                                    maxChars: 42,
                                    replacement: '…',
                                  ),
                          onTap: () async {
                            context.pushNamed(
                              CallToActionWidget.routeName,
                              extra: <String, dynamic>{
                                kTransitionInfoKey: TransitionInfo(
                                  hasTransition: true,
                                  transitionType:
                                      PageTransitionType.bottomToTop,
                                ),
                              },
                            );
                          },
                          onClear: () {
                            FFAppState().calltoactionenabled = false;
                            FFAppState().calltoactiontext = '';
                            FFAppState().calltoactionurl = '';
                            FFAppState().update(() {});
                          },
                        )
                      else
                        createChoiceRow(
                          context,
                          label: 'Add call to action',
                          value: 'None',
                          onTap: () async {
                            context.pushNamed(
                              CallToActionWidget.routeName,
                              extra: <String, dynamic>{
                                kTransitionInfoKey: TransitionInfo(
                                  hasTransition: true,
                                  transitionType:
                                      PageTransitionType.bottomToTop,
                                ),
                              },
                            );
                          },
                        ),
                      createInnerDivider(),
                      _locationRow(),
                    ],
                  ),
                ),
                const SizedBox(height: 16.0),
                // ── Privacy toggles ──────────────────────────────────────────
                createCard(
                  context,
                  child: Column(
                    children: [
                      createToggleRow(
                        context,
                        label: 'Hide like and view counts',
                        subtitle: 'Only you will see totals',
                        value: _model.switchValue1!,
                        onChanged: (v) =>
                            safeSetState(() => _model.switchValue1 = v),
                      ),
                      createInnerDivider(),
                      createToggleRow(
                        context,
                        label: 'Turn off commenting',
                        subtitle: 'You can change this later',
                        value: _model.switchValue2!,
                        onChanged: (v) =>
                            safeSetState(() => _model.switchValue2 = v),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}
