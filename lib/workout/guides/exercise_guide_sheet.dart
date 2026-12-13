import 'package:flutter/material.dart';

import '/flutter_flow/app_localization.dart';
import 'exercise_guide.dart';
import 'exercise_guide_service.dart';

const _green = Color(0xFF1FE276);
const _muted = Color(0xFF9A9A9A);

TextStyle _text(double size,
        {Color color = Colors.white,
        FontWeight weight = FontWeight.w400,
        double height = 1.45}) =>
    TextStyle(
        fontFamily: 'Poppins',
        fontSize: size,
        color: color,
        fontWeight: weight,
        height: height);

/// Written instructions for [exerciseName]. [workoutExercises] are the other
/// exercises of the same AI workout: if a guide is missing, one request fills
/// the whole workout so the next taps open at once.
Future<void> showExerciseGuide(
  BuildContext context, {
  required String exerciseName,
  Iterable<String> workoutExercises = const [],
  ExerciseGuideService? service,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0xFF0B0B0B),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => ExerciseGuideSheet(
        exerciseName: exerciseName,
        workoutExercises: workoutExercises,
        service: service,
      ),
    );

class ExerciseGuideSheet extends StatefulWidget {
  const ExerciseGuideSheet({
    super.key,
    required this.exerciseName,
    this.workoutExercises = const [],
    this.service,
  });

  final String exerciseName;
  final Iterable<String> workoutExercises;
  final ExerciseGuideService? service;

  @override
  State<ExerciseGuideSheet> createState() => _ExerciseGuideSheetState();
}

class _ExerciseGuideSheetState extends State<ExerciseGuideSheet> {
  ExerciseGuide? _guide;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    ExerciseGuide? guide;
    try {
      final key = exerciseGuideKey(widget.exerciseName);
      guide = (await ExerciseGuideStore.loadAll())[key];
      guide ??= (await (widget.service ?? ExerciseGuideService())
          .ensure([widget.exerciseName, ...widget.workoutExercises]))[key];
    } catch (_) {
      // Shown as unavailable below, with a retry.
    }
    if (!mounted) return;
    setState(() {
      _guide = guide;
      _loading = false;
    });
  }

  void _retry() {
    setState(() => _loading = true);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final guide = _guide;
    return ConstrainedBox(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 8, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 9),
                    child: Text(widget.exerciseName,
                        style: _text(19, weight: FontWeight.w700, height: 1.2)),
                  ),
                ),
                IconButton(
                  tooltip: context.uiText('Close'),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
              ],
            ),
          ),
          if (_loading)
            _message(
              const SizedBox.square(
                  dimension: 26,
                  child: CircularProgressIndicator(
                      color: _green, strokeWidth: 2.5)),
              context.uiText('Preparing instructions...'),
            )
          else if (guide == null)
            _message(
              const Icon(Icons.info_outline_rounded, color: _muted, size: 28),
              context.uiText('Instructions are not available right now.'),
              action: TextButton(
                key: const ValueKey('retry-exercise-guide'),
                onPressed: _retry,
                child: Text(context.uiText('Try again'),
                    style: _text(13, color: _green, weight: FontWeight.w700)),
              ),
            )
          else
            Flexible(child: _content(context, guide)),
        ],
      ),
    );
  }

  Widget _message(Widget leading, String text, {Widget? action}) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 36, 24, 48),
        child: Column(
          children: [
            leading,
            const SizedBox(height: 14),
            Text(text,
                textAlign: TextAlign.center, style: _text(13, color: _muted)),
            if (action != null) action,
          ],
        ),
      );

  Widget _content(BuildContext context, ExerciseGuide guide) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
        children: [
          if (guide.muscles.isNotEmpty)
            Text(guide.muscles.join(' · '),
                style: _text(13, color: _green, weight: FontWeight.w600)),
          const SizedBox(height: 22),
          Text(context.uiText('How to do it'),
              style: _text(15, weight: FontWeight.w700)),
          const SizedBox(height: 12),
          for (final (index, step) in guide.steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 28,
                    child: Text('${index + 1}',
                        style:
                            _text(14, color: _green, weight: FontWeight.w700)),
                  ),
                  Expanded(child: Text(step, style: _text(14))),
                ],
              ),
            ),
          if (guide.mistakes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(context.uiText('Common mistakes'),
                style: _text(15, weight: FontWeight.w700)),
            const SizedBox(height: 12),
            for (final mistake in guide.mistakes)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(
                      width: 28,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(Icons.close_rounded,
                              color: Color(0xFFF07474), size: 17),
                        ),
                      ),
                    ),
                    Expanded(
                        child: Text(mistake,
                            style: _text(14, color: const Color(0xFFC9C9C9)))),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 12),
          Text(
              context.uiText(
                  'Written by AI as general guidance. Stop if you feel pain.'),
              style: _text(11, color: _muted)),
        ],
      );
}
