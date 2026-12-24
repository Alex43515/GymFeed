import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '/backend/media/media_color.dart';
import '/backend/media/photo_colors.dart';
import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'create_ui.dart';
import 'media_edit_tools.dart';

/// One filter and how strong it is.
typedef PhotoLook = ({MediaFilter filter, double strength});

const PhotoLook plainLook = (filter: MediaFilter.original, strength: 1.0);

/// The chosen look and [photos] with it, in the same order. Null when the
/// person leaves without choosing.
Future<(PhotoLook, List<Uint8List>)?> choosePhotosFilter(
  BuildContext context,
  List<Uint8List> photos, {
  PhotoLook start = plainLook,
}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => PhotosFilterScreen(photos: photos, start: start),
  ),
);

class PhotosFilterScreen extends StatefulWidget {
  const PhotosFilterScreen({
    super.key,
    required this.photos,
    this.start = plainLook,
  });

  final List<Uint8List> photos;
  final PhotoLook start;

  @override
  State<PhotosFilterScreen> createState() => _PhotosFilterScreenState();
}

class _PhotosFilterScreenState extends State<PhotosFilterScreen> {
  final _pages = PageController(viewportFraction: 0.84);
  late PhotoLook _look = widget.start;
  int _page = 0;
  bool _comparing = false;
  bool _working = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  ColorMatrix get _colors => fadeColors(_look.filter.colors, _look.strength);

  Future<void> _done() async {
    setState(() => _working = true);
    try {
      final colors = combinedColors([_colors]);
      // One after another, because large photos need a lot of memory.
      final result = <Uint8List>[
        for (final photo in widget.photos)
          colors == null ? photo : await colorPhoto(photo, colors),
      ];
      if (mounted) Navigator.of(context).pop((_look, result));
    } catch (error) {
      debugPrint('Filter for all photos failed: $error');
      if (!mounted) return;
      setState(() => _working = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.uiText('Your changes could not be saved.')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    return PopScope(
      canPop: !_working,
      child: Scaffold(
        backgroundColor: theme.primaryBackground,
        appBar: AppBar(
          backgroundColor: theme.secondary,
          automaticallyImplyLeading: false,
          centerTitle: true,
          leading: IconButton(
            key: const Key('photos-filter-close'),
            tooltip: context.uiText('Close'),
            onPressed: _working ? null : () => Navigator.of(context).pop(),
            icon: Icon(Icons.close_rounded, color: theme.tertiary, size: 24),
          ),
          title: Text(
            context.uiText('Filter for all photos'),
            style: theme.titleMedium.override(
              fontFamily: 'Poppins',
              fontSize: 17,
              letterSpacing: 0,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: GestureDetector(
                  onLongPressStart: (_) => setState(() => _comparing = true),
                  onLongPressEnd: (_) => setState(() => _comparing = false),
                  child: PageView.builder(
                    controller: _pages,
                    itemCount: widget.photos.length,
                    onPageChanged: (page) => setState(() => _page = page),
                    itemBuilder: (_, index) => Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 12,
                      ),
                      child: Center(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: ColorFiltered(
                            colorFilter: ColorFilter.matrix(
                              _comparing ? sameColors : _colors,
                            ),
                            child: Image.memory(
                              widget.photos[index],
                              cacheWidth: 1080,
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Text(
                context.uiText('{0} of {1}', [_page + 1, widget.photos.length]),
                style: theme.bodySmall.override(
                  fontFamily: 'Poppins',
                  color: kCreateHint,
                  fontSize: 12,
                  letterSpacing: 0,
                  fontWeight: FontWeight.normal,
                ),
              ),
              const SizedBox(height: 4),
              IgnorePointer(
                ignoring: _working,
                child: MediaFilterTools(
                  picture: widget.photos[_page],
                  filter: _look.filter,
                  strength: _look.strength,
                  onFilter: (value) =>
                      setState(() => _look = (filter: value, strength: 1)),
                  onStrength: (value) => setState(
                    () => _look = (filter: _look.filter, strength: value),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: createPrimaryButton(
                  context,
                  label: context.uiText('Apply to all'),
                  loading: _working,
                  onTap: _working ? null : _done,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
