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

/// Opens the instructions that were saved with the plan. Nothing is requested
/// here: an exercise without saved instructions has no "How to" button.
Future<void> showExerciseGuide(
    BuildContext context, String exerciseName) async {
  final guide =
      (await ExerciseGuideStore.loadAll())[exerciseGuideKey(exerciseName)];
  if (guide == null || !context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: const Color(0xFF0B0B0B),
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) =>
        ExerciseGuideSheet(exerciseName: exerciseName, guide: guide),
  );
}

class ExerciseGuideSheet extends StatelessWidget {
  const ExerciseGuideSheet(
      {super.key, required this.exerciseName, required this.guide});

  final String exerciseName;
  final ExerciseGuide guide;

  @override
  Widget build(BuildContext context) {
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
                    child: Text(exerciseName,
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
          Flexible(child: _content(context)),
        ],
      ),
    );
  }

  Widget _content(BuildContext context) => ListView(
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
