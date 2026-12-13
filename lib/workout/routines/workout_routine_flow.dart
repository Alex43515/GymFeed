import '/flutter_flow/app_localization.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '/components/send_post/send_post_widget.dart';
import '/workout/guides/exercise_guide.dart';
import '/workout/guides/exercise_guide_service.dart';
import '/workout/guides/exercise_guide_sheet.dart';
import '/workout/progress/exercise_progress.dart';
import '/workout/progress/exercise_progress_widget.dart';
import '/workout/progress/rest_alerts.dart';

import 'exercise_video_sheet.dart';
import 'workout_routine_models.dart';
import 'workout_routine_store.dart';
import 'workout_unit_selector.dart';
import 'workout_units.dart';

const _routineBg = Color(0xFF090909);
const _routineSurface = Color(0xFF151515);
const _routineBorder = Color(0xFF292929);
const _routineMuted = Color(0xFF8B8B8B);
const _routineGreen = Color(0xFF1FE276);
const _recordGold = Color(0xFFFFBE4D);
const _restOptions = [0, 30, 45, 60, 90, 120, 150, 180, 240, 300];

Future<bool?> _confirmExerciseRemoval(BuildContext context, String name,
        {bool fromRoutine = false}) =>
    showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.uiText('Remove exercise?')),
        content: Text(fromRoutine
            ? context
                .uiText('Remove {0} and its sets from this routine?', [name])
            : context
                .uiText('Remove {0} and its sets from this workout?', [name])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.uiText('Cancel'))),
          TextButton(
              key: const ValueKey('confirm-remove-exercise'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.uiText('Remove'))),
        ],
      ),
    );

const workoutExerciseLibrary = [
  'Bench Press',
  'Squat',
  'Deadlift',
  'Overhead Press',
  'Pull Up',
  'Barbell Row',
  'Incline DB Press',
  'Lat Pulldown',
  'Leg Press',
  'Bicep Curl',
  'Triceps Pushdown',
  'Lateral Raise',
  'Plank',
  'Side Plank',
  'Yoga Flow',
];

/// Exercises of [routine] that can open written instructions: everything AI
/// planned, plus any other exercise whose guide is already on the device.
Future<Set<String>> _loadGuideKeys(WorkoutRoutine routine) async => {
      ...(await ExerciseGuideStore.loadAll()).keys,
      if (isAiWorkout(routine))
        for (final exercise in routine.exercises)
          exerciseGuideKey(exercise.name),
    };

void _openGuide(BuildContext context, WorkoutRoutine routine, String name) =>
    showExerciseGuide(
      context,
      exerciseName: name,
      workoutExercises: isAiWorkout(routine)
          ? routine.exercises.map((exercise) => exercise.name)
          : const [],
    );

TextStyle _routineText({
  double size = 14,
  Color color = Colors.white,
  FontWeight weight = FontWeight.w400,
  double height = 1.3,
}) =>
    TextStyle(
      fontFamily: 'Poppins',
      fontSize: size,
      color: color,
      fontWeight: weight,
      height: height,
    );

String workoutDurationLabel(int seconds) {
  final minutes = seconds ~/ 60;
  final remaining = seconds % 60;
  return '$minutes:${remaining.toString().padLeft(2, '0')}';
}

Future<String?> showWorkoutExerciseLibrary(
  BuildContext context, {
  Iterable<String> excluded = const [],
}) async {
  final excludedSet = excluded.toSet();
  final customController = TextEditingController();
  try {
    return await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        void submitCustomExercise() {
          final name = customController.text.trim();
          if (name.isEmpty) return;
          if (excludedSet.any(
              (exercise) => exercise.toLowerCase() == name.toLowerCase())) {
            ScaffoldMessenger.of(sheetContext).showSnackBar(
              SnackBar(
                  content:
                      Text(context.uiText('That exercise is already added.'))),
            );
            return;
          }
          Navigator.pop(sheetContext, name);
        }

        return DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.5,
          maxChildSize: 0.94,
          builder: (context, controller) => Container(
            decoration: const BoxDecoration(
              color: _routineSurface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              border: Border(top: BorderSide(color: _routineBorder)),
            ),
            child: Column(
              children: [
                const SizedBox(height: 11),
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFF4A4A4A),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(context.uiText('Add exercise'),
                            style: _routineText(
                                size: 20, weight: FontWeight.w700)),
                      ),
                      IconButton(
                        tooltip: context.uiText('Close exercise library'),
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close_rounded,
                            color: Colors.white),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: TextField(
                    key: const ValueKey('custom-exercise-name'),
                    controller: customController,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => submitCustomExercise(),
                    style: _routineText(size: 14, weight: FontWeight.w600),
                    decoration: InputDecoration(
                      hintText: context.uiText('Enter a custom exercise'),
                      hintStyle: _routineText(size: 13, color: _routineMuted),
                      filled: true,
                      fillColor: const Color(0xFF101010),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 15, vertical: 14),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(15),
                        borderSide: const BorderSide(color: _routineBorder),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(15),
                        borderSide: const BorderSide(color: _routineGreen),
                      ),
                      suffixIcon: IconButton(
                        key: const ValueKey('add-custom-exercise'),
                        tooltip: context.uiText('Add custom exercise'),
                        onPressed: submitCustomExercise,
                        icon: const Icon(Icons.add_circle_rounded,
                            color: _routineGreen),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    controller: controller,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                    itemCount: workoutExerciseLibrary.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, index) {
                      final name = workoutExerciseLibrary[index];
                      final selected = excludedSet.contains(name);
                      return Material(
                        color: const Color(0xFF111111),
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          key: ValueKey('exercise-library-$name'),
                          onTap: selected
                              ? null
                              : () => Navigator.pop(sheetContext, name),
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 14),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: _routineBorder),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF123821),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                      Icons.fitness_center_rounded,
                                      color: _routineGreen,
                                      size: 18),
                                ),
                                const SizedBox(width: 13),
                                Expanded(
                                  child: Text(context.uiText(name),
                                      style: _routineText(
                                          size: 14,
                                          color: selected
                                              ? _routineMuted
                                              : Colors.white,
                                          weight: FontWeight.w600)),
                                ),
                                Text(selected ? context.uiText('Added') : '+',
                                    style: _routineText(
                                        size: selected ? 11 : 24,
                                        color: selected
                                            ? _routineMuted
                                            : _routineGreen,
                                        weight: FontWeight.w700)),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  } finally {
    // A modal route completes its future before the closing animation has
    // stopped building. Dispose after that transition releases the field.
    unawaited(Future<void>.delayed(
      const Duration(milliseconds: 500),
      customController.dispose,
    ));
  }
}

class _RoutineSetDraft {
  _RoutineSetDraft(RoutineSetTarget target)
      : weightController =
            WorkoutWeightController(target.weightKg, WorkoutWeightUnit.lb),
        repsController = TextEditingController(
            text: '${target.reps > 0 ? target.reps : 10}'),
        minutesController = TextEditingController(
            text: formatWorkoutNumber((target.durationSeconds ?? 60) / 60));

  final WorkoutWeightController weightController;
  final TextEditingController repsController;
  final TextEditingController minutesController;

  RoutineSetTarget? toTarget({required bool timed}) {
    if (timed) {
      final seconds = workoutDurationFromMinutes(minutesController.text);
      return seconds == null
          ? null
          : RoutineSetTarget(weightKg: 0, reps: 0, durationSeconds: seconds);
    }
    final weight = weightController.kilograms;
    final reps = int.tryParse(repsController.text.trim());
    if (weight == null || weight < 0 || reps == null || reps <= 0) return null;
    return RoutineSetTarget(weightKg: weight, reps: reps);
  }

  void dispose() {
    weightController.dispose();
    repsController.dispose();
    minutesController.dispose();
  }
}

class RoutineSetEditorWidget extends StatefulWidget {
  const RoutineSetEditorWidget({
    super.key,
    required this.exerciseName,
    required this.initialSets,
  });

  final String exerciseName;
  final List<RoutineSetTarget> initialSets;

  @override
  State<RoutineSetEditorWidget> createState() => _RoutineSetEditorWidgetState();
}

class _RoutineSetEditorWidgetState extends State<RoutineSetEditorWidget> {
  late final List<_RoutineSetDraft> _sets;
  bool _timed = false;
  WorkoutWeightUnit _unit = WorkoutWeightUnit.lb;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialSets.isEmpty
        ? const [RoutineSetTarget(weightKg: 0, reps: 10)]
        : widget.initialSets;
    _sets = initial.map(_RoutineSetDraft.new).toList();
    _timed = initial.any((set) => set.isTimed);
  }

  @override
  void dispose() {
    for (final set in _sets) {
      set.dispose();
    }
    super.dispose();
  }

  void _addSet() {
    if (_sets.length >= 10) return;
    final previous = _sets.last.toTarget(timed: _timed) ??
        const RoutineSetTarget(weightKg: 0, reps: 10);
    final draft = _RoutineSetDraft(previous)
      ..weightController.changeUnit(_unit);
    setState(() => _sets.add(draft));
  }

  void _removeSet(int index) {
    if (_sets.length <= 1) return;
    final removed = _sets.removeAt(index);
    removed.dispose();
    setState(() {});
  }

  void _save() {
    final targets = _sets.map((set) => set.toTarget(timed: _timed)).toList();
    if (targets.any((target) => target == null)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_timed
            ? context
                .uiText('Enter a duration greater than zero for every set.')
            : context.uiText(
                'Enter a valid weight and at least 1 rep for every set.')),
      ));
      return;
    }
    Navigator.pop(
      context,
      targets.cast<RoutineSetTarget>(),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String suffix,
    required Key fieldKey,
    bool decimal = false,
  }) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      textAlign: TextAlign.center,
      style: _routineText(size: 15, weight: FontWeight.w700),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: _routineText(size: 11, color: _routineMuted),
        suffixText: suffix,
        suffixStyle: _routineText(size: 11, color: _routineMuted),
        filled: true,
        fillColor: const Color(0xFF101010),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: _routineBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: _routineGreen),
        ),
      ),
    );
  }

  Widget _setCard(int index) {
    final set = _sets[index];
    return Container(
      key: ValueKey('routine-set-${index + 1}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 14),
      decoration: BoxDecoration(
        color: _routineSurface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: _routineBorder),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(context.uiText('Set {0}', [index + 1]),
                    style: _routineText(size: 14, weight: FontWeight.w700)),
              ),
              IconButton(
                key: ValueKey('remove-routine-set-${index + 1}'),
                tooltip: context.uiText('Remove set'),
                onPressed: _sets.length <= 1 ? null : () => _removeSet(index),
                icon: const Icon(Icons.delete_outline_rounded, size: 19),
                color: _routineMuted,
                disabledColor: const Color(0xFF424242),
              ),
            ],
          ),
          Row(
            children: [
              if (!_timed) ...[
                Expanded(
                  child: _field(
                    fieldKey: ValueKey('routine-set-weight-${index + 1}'),
                    controller: set.weightController,
                    label: 'Weight',
                    suffix: _unit.name,
                    decimal: true,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: _field(
                  fieldKey: ValueKey(
                      'routine-set-${_timed ? 'minutes' : 'reps'}-${index + 1}'),
                  controller:
                      _timed ? set.minutesController : set.repsController,
                  label: _timed ? 'Duration' : 'Reps',
                  suffix: _timed ? 'min' : 'reps',
                  decimal: _timed,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
          textScaler: media.textScaler.clamp(maxScaleFactor: 1.3)),
      child: Scaffold(
        backgroundColor: _routineBg,
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 62,
                child: Row(
                  children: [
                    IconButton(
                      tooltip: context.uiText('Back'),
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back_ios_new_rounded,
                          color: Colors.white, size: 20),
                    ),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(widget.exerciseName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _routineText(
                                  size: 16, weight: FontWeight.w700)),
                          Text(context.uiText('Set targets'),
                              style:
                                  _routineText(size: 10, color: _routineMuted)),
                        ],
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('save-routine-sets'),
                      onPressed: _save,
                      child: Text(context.uiText('Done'),
                          style: _routineText(
                              size: 13,
                              color: _routineGreen,
                              weight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        SegmentedButton<bool>(
                          key: const ValueKey('routine-tracking-mode'),
                          segments: [
                            ButtonSegment(
                                value: false,
                                label: Text(context.uiText('Reps'))),
                            ButtonSegment(
                                value: true,
                                label: Text(context.uiText('Time')))
                          ],
                          selected: {_timed},
                          showSelectedIcon: false,
                          onSelectionChanged: (selected) =>
                              setState(() => _timed = selected.single),
                          style: SegmentedButton.styleFrom(
                              foregroundColor: _routineMuted,
                              selectedForegroundColor: _routineBg,
                              selectedBackgroundColor: _routineGreen),
                        ),
                        WorkoutUnitSelector(onChanged: (unit) {
                          for (final set in _sets) {
                            set.weightController.changeUnit(unit);
                          }
                          setState(() => _unit = unit);
                        }),
                      ],
                    ),
                    const SizedBox(height: 16),
                    ...List.generate(_sets.length, _setCard),
                    const SizedBox(height: 4),
                    OutlinedButton.icon(
                      key: const ValueKey('add-routine-set'),
                      onPressed: _sets.length >= 10 ? null : _addSet,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        side: const BorderSide(color: _routineBorder),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                      icon: const Icon(Icons.add_rounded,
                          color: _routineGreen, size: 20),
                      label: Text(context.uiText('Add set'),
                          style: _routineText(
                              size: 13,
                              color: _routineGreen,
                              weight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RoutineBuilderWidget extends StatefulWidget {
  const RoutineBuilderWidget({
    super.key,
    this.routine,
    this.initialExerciseName,
    this.onSaved,
    this.title,
    this.exerciseFooterBuilder,
  });

  final WorkoutRoutine? routine;
  final String? initialExerciseName;

  /// Extra content under each exercise card; the training-plan builder puts
  /// the exercise's explanation-video upload here.
  final Widget Function(BuildContext context, RoutineExercise exercise)?
      exerciseFooterBuilder;

  /// When set, the edited routine is handed back here instead of being saved
  /// to the user's routine library (used by the training-plan builder).
  final ValueChanged<WorkoutRoutine>? onSaved;
  final String? title;

  @override
  State<RoutineBuilderWidget> createState() => _RoutineBuilderWidgetState();
}

class _RoutineBuilderWidgetState extends State<RoutineBuilderWidget> {
  late final TextEditingController _nameController;
  late final List<RoutineExercise> _exercises;
  bool _saving = false;

  bool get _editing => widget.routine != null;

  @override
  void initState() {
    super.initState();
    final initialExercise = widget.initialExerciseName?.trim() ?? '';
    _nameController = TextEditingController(
      text: widget.routine?.name ??
          (initialExercise.isEmpty ? '' : '$initialExercise routine'),
    );
    _exercises = List<RoutineExercise>.from(
        widget.routine?.exercises ?? const <RoutineExercise>[]);
    if (widget.routine == null && initialExercise.isNotEmpty) {
      _exercises.add(RoutineExercise(name: initialExercise));
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _addExercise() async {
    final selected = await showWorkoutExerciseLibrary(
      context,
      excluded: _exercises.map((item) => item.name),
    );
    if (selected == null || !mounted) return;
    setState(() => _exercises.add(RoutineExercise(name: selected)));
  }

  Future<void> _editExerciseSets(int index) async {
    final exercise = _exercises[index];
    final targets = await Navigator.of(context)
        .push<List<RoutineSetTarget>>(MaterialPageRoute(
      settings: const RouteSettings(name: 'routine-set-editor'),
      builder: (_) => RoutineSetEditorWidget(
        exerciseName: exercise.name,
        initialSets: exercise.plannedSets,
      ),
    ));
    if (targets == null || targets.isEmpty || !mounted) return;
    final first = targets.first;
    setState(() => _exercises[index] = exercise.copyWith(
          setCount: targets.length,
          defaultWeightKg: first.weightKg,
          defaultReps: first.reps,
          setTargets: List<RoutineSetTarget>.unmodifiable(targets),
        ));
  }

  void _changeSetCount(int index, int change) {
    final exercise = _exercises[index];
    final targets = List<RoutineSetTarget>.from(exercise.plannedSets);
    if (change < 0 && targets.length > 1) {
      targets.removeLast();
    } else if (change > 0 && targets.length < 10) {
      targets.add(targets.last);
    } else {
      return;
    }
    final first = targets.first;
    setState(() => _exercises[index] = exercise.copyWith(
          setCount: targets.length,
          defaultWeightKg: first.weightKg,
          defaultReps: first.reps,
          setTargets: List<RoutineSetTarget>.unmodifiable(targets),
        ));
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty || _exercises.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(name.isEmpty
            ? context.uiText('Give your routine a name.')
            : context.uiText('Add at least one exercise.')),
      ));
      return;
    }
    setState(() => _saving = true);
    final existing = widget.routine;
    final routine = WorkoutRoutine(
      id: existing?.id ??
          'routine-${DateTime.now().microsecondsSinceEpoch.toString()}',
      name: name,
      category: existing?.category ?? 'Custom',
      exercises: List.unmodifiable(_exercises),
      createdAt: existing?.createdAt ?? DateTime.now(),
      lastPerformedAt: existing?.lastPerformedAt,
    );
    if (widget.onSaved != null) {
      widget.onSaved!(routine);
    } else {
      await WorkoutRoutineStore.saveRoutine(routine);
    }
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  Widget _exerciseCard(int index) {
    final exercise = _exercises[index];
    return Padding(
      key: ValueKey('routine-exercise-${exercise.name}'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: _routineSurface,
        borderRadius: BorderRadius.circular(17),
        child: InkWell(
          key: ValueKey('edit-routine-sets-${exercise.name}'),
          onTap: () => _editExerciseSets(index),
          borderRadius: BorderRadius.circular(17),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(17),
              border: Border.all(color: _routineBorder),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: const Color(0xFF121B15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _routineBorder),
                      ),
                      child: const Icon(Icons.fitness_center_rounded,
                          color: _routineGreen, size: 17),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(exercise.name,
                              style: _routineText(
                                  size: 14, weight: FontWeight.w700)),
                          Text(
                              context.uiText('{0} sets · {1}', [
                                exercise.setCount,
                                exercise.plannedSets.first.isTimed
                                    ? 'Time'
                                    : 'Reps'
                              ]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  _routineText(size: 10, color: _routineMuted)),
                        ],
                      ),
                    ),
                    IconButton(
                      key: ValueKey('decrease-sets-${exercise.name}'),
                      tooltip: context.uiText('Decrease sets'),
                      constraints:
                          const BoxConstraints.tightFor(width: 32, height: 32),
                      padding: EdgeInsets.zero,
                      onPressed: exercise.setCount <= 1
                          ? null
                          : () => _changeSetCount(index, -1),
                      icon: const Icon(Icons.remove_rounded, size: 18),
                      color: Colors.white,
                      disabledColor: const Color(0xFF4A4A4A),
                    ),
                    Container(
                      width: 30,
                      alignment: Alignment.center,
                      child: Text('${exercise.setCount}',
                          style:
                              _routineText(size: 13, weight: FontWeight.w700)),
                    ),
                    IconButton(
                      key: ValueKey('increase-sets-${exercise.name}'),
                      tooltip: context.uiText('Increase sets'),
                      constraints:
                          const BoxConstraints.tightFor(width: 32, height: 32),
                      padding: EdgeInsets.zero,
                      onPressed: exercise.setCount >= 10
                          ? null
                          : () => _changeSetCount(index, 1),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      color: _routineGreen,
                    ),
                    IconButton(
                      key: ValueKey('remove-exercise-${exercise.name}'),
                      tooltip: context.uiText('Remove exercise'),
                      constraints:
                          const BoxConstraints.tightFor(width: 32, height: 32),
                      padding: EdgeInsets.zero,
                      onPressed: () =>
                          setState(() => _exercises.removeAt(index)),
                      icon: const Icon(Icons.delete_outline_rounded, size: 19),
                      color: _routineMuted,
                    ),
                  ],
                ),
                if (widget.exerciseFooterBuilder != null)
                  widget.exerciseFooterBuilder!(context, exercise),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
          textScaler: media.textScaler.clamp(maxScaleFactor: 1.3)),
      child: Scaffold(
        backgroundColor: _routineBg,
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 62,
                child: Row(
                  children: [
                    IconButton(
                      tooltip: context.uiText('Close'),
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded,
                          color: Colors.white, size: 25),
                    ),
                    Expanded(
                      child: Text(
                          widget.title ??
                              (_editing ? 'Edit routine' : 'New routine'),
                          textAlign: TextAlign.center,
                          style:
                              _routineText(size: 17, weight: FontWeight.w700)),
                    ),
                    TextButton(
                      key: const ValueKey('save-routine'),
                      onPressed: _saving ? null : _save,
                      child: Text(
                          _saving
                              ? context.uiText('Saving…')
                              : context.uiText('Save'),
                          style: _routineText(
                              size: 13,
                              color: _routineGreen,
                              weight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
                  children: [
                    TextField(
                      key: const ValueKey('routine-name'),
                      controller: _nameController,
                      textCapitalization: TextCapitalization.words,
                      style: _routineText(size: 16, weight: FontWeight.w600),
                      decoration: InputDecoration(
                        hintText: context.uiText('Routine name'),
                        hintStyle: _routineText(size: 15, color: _routineMuted),
                        filled: true,
                        fillColor: _routineSurface,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 15),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: _routineBorder),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: _routineBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: _routineGreen),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Align(
                        alignment: Alignment.centerRight,
                        child: WorkoutUnitSelector()),
                    const SizedBox(height: 16),
                    Text(context.uiText('Exercises'),
                        style: _routineText(
                            size: 14,
                            color: _routineMuted,
                            weight: FontWeight.w600)),
                    const SizedBox(height: 11),
                    if (_exercises.isEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 25, vertical: 35),
                        decoration: BoxDecoration(
                          color: _routineSurface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: _routineBorder),
                        ),
                        child: Text(
                          context.uiText(
                              'No exercises yet. Add them from the library to build your routine.'),
                          textAlign: TextAlign.center,
                          style: _routineText(size: 12, color: _routineMuted),
                        ),
                      )
                    else
                      ...List.generate(
                          _exercises.length, (index) => _exerciseCard(index)),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      key: const ValueKey('add-routine-exercise'),
                      onPressed: _addExercise,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(54),
                        side: const BorderSide(color: _routineBorder),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(17)),
                      ),
                      icon: const Icon(Icons.add_rounded,
                          color: _routineGreen, size: 20),
                      label: Text(context.uiText('Add exercise'),
                          style: _routineText(
                              size: 13,
                              color: _routineGreen,
                              weight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RoutineDetailWidget extends StatefulWidget {
  const RoutineDetailWidget({super.key, required this.routine});

  final WorkoutRoutine routine;

  @override
  State<RoutineDetailWidget> createState() => _RoutineDetailWidgetState();
}

class _RoutineDetailWidgetState extends State<RoutineDetailWidget> {
  late WorkoutRoutine _routine;
  bool _routineChanged = false;
  Set<String> _guideKeys = const {};

  @override
  void initState() {
    super.initState();
    _routine = widget.routine;
    unawaited(_loadExerciseGuides());
  }

  Future<void> _loadExerciseGuides() async {
    final keys = await _loadGuideKeys(_routine);
    if (mounted && keys.isNotEmpty) setState(() => _guideKeys = keys);
  }

  Future<void> _editExerciseSets(int index) async {
    final exercise = _routine.exercises[index];
    final targets = await Navigator.of(context)
        .push<List<RoutineSetTarget>>(MaterialPageRoute(
      settings: const RouteSettings(name: 'routine-detail-set-editor'),
      builder: (_) => RoutineSetEditorWidget(
        exerciseName: exercise.name,
        initialSets: exercise.plannedSets,
      ),
    ));
    if (targets == null || targets.isEmpty || !mounted) return;

    final exercises = List<RoutineExercise>.from(_routine.exercises);
    final first = targets.first;
    exercises[index] = exercise.copyWith(
      setCount: targets.length,
      defaultWeightKg: first.weightKg,
      defaultReps: first.reps,
      setTargets: List<RoutineSetTarget>.unmodifiable(targets),
    );
    final updated = _routine.copyWith(
        exercises: List<RoutineExercise>.unmodifiable(exercises));
    await WorkoutRoutineStore.saveRoutine(updated);
    if (!mounted) return;
    setState(() {
      _routine = updated;
      _routineChanged = true;
    });
  }

  Future<void> _startWorkout(BuildContext context) async {
    final completed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'active-workout'),
        builder: (_) => ActiveWorkoutWidget(routine: _routine),
      ),
    );
    if (completed == true && context.mounted) {
      Navigator.pop(context, true);
    }
  }

  Future<void> _removeExercise(int index) async {
    final exercise = _routine.exercises[index];
    final remove = await _confirmExerciseRemoval(context, exercise.name,
        fromRoutine: true);
    if (remove != true || !mounted) return;
    final updated =
        await WorkoutRoutineStore.removeRoutineExercise(_routine, index);
    if (!mounted) return;
    setState(() {
      _routine = updated;
      _routineChanged = true;
    });
  }

  Future<void> _shareWorkout(BuildContext context) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => SendPostWidget(workout: _routine.toJson()),
      );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
          textScaler: media.textScaler.clamp(maxScaleFactor: 1.3)),
      child: Scaffold(
        backgroundColor: _routineBg,
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 62,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        tooltip: context.uiText('Back'),
                        onPressed: () =>
                            Navigator.pop(context, _routineChanged),
                        icon: const Icon(Icons.arrow_back_ios_new_rounded,
                            color: Colors.white, size: 21),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        tooltip: context.uiText('Share workout'),
                        onPressed: () => _shareWorkout(context),
                        icon: const Icon(Icons.ios_share_rounded,
                            color: Colors.white, size: 21),
                      ),
                    ),
                    Text(context.uiText('Routine'),
                        style: _routineText(size: 16, weight: FontWeight.w700)),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                  children: [
                    Text(_routine.name,
                        style: _routineText(
                            size: 25, weight: FontWeight.w700, height: 1.15)),
                    const SizedBox(height: 4),
                    Text(_routine.category,
                        style: _routineText(
                            size: 12,
                            color: _routineGreen,
                            weight: FontWeight.w600)),
                    const Align(
                        alignment: Alignment.centerRight,
                        child: WorkoutUnitSelector()),
                    const SizedBox(height: 25),
                    Text(context.uiText('Exercises'),
                        style: _routineText(
                            size: 13,
                            color: _routineMuted,
                            weight: FontWeight.w600)),
                    const SizedBox(height: 10),
                    ...List.generate(_routine.exercises.length, (index) {
                      final exercise = _routine.exercises[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Material(
                          color: _routineSurface,
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            key: ValueKey('edit-detail-sets-${exercise.name}'),
                            onTap: () => _editExerciseSets(index),
                            borderRadius: BorderRadius.circular(18),
                            child: Container(
                              padding: const EdgeInsets.all(15),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: _routineBorder),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 43,
                                    height: 43,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF121B15),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: _routineBorder),
                                    ),
                                    child: const Icon(
                                        Icons.fitness_center_rounded,
                                        color: _routineGreen,
                                        size: 17),
                                  ),
                                  const SizedBox(width: 13),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(exercise.name,
                                            style: _routineText(
                                                size: 14,
                                                weight: FontWeight.w700)),
                                        Text(
                                            context.uiText('{0} sets - {1}', [
                                              exercise.setCount,
                                              exercise.plannedSets.first.isTimed
                                                  ? 'Time'
                                                  : 'Reps'
                                            ]),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: _routineText(
                                                size: 10,
                                                color: _routineMuted)),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    key: ValueKey(
                                        'detail-progress-${exercise.name}'),
                                    tooltip: context.uiText('Progress'),
                                    onPressed: () => openExerciseProgress(
                                        context, exercise.name),
                                    icon: const Icon(Icons.show_chart_rounded,
                                        color: _routineGreen, size: 20),
                                  ),
                                  if (_guideKeys.contains(
                                      exerciseGuideKey(exercise.name)))
                                    IconButton(
                                      key: ValueKey(
                                          'detail-guide-${exercise.name}'),
                                      tooltip: context.uiText('How to'),
                                      onPressed: () => _openGuide(
                                          context, _routine, exercise.name),
                                      icon: const Icon(Icons.menu_book_rounded,
                                          color: _routineGreen, size: 20),
                                    ),
                                  IconButton(
                                    key: ValueKey(
                                        'remove-detail-exercise-${exercise.name}'),
                                    tooltip:
                                        context.uiText('Remove from routine'),
                                    onPressed: () => _removeExercise(index),
                                    icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: Color(0xFFF07474),
                                        size: 21),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                decoration: const BoxDecoration(
                  color: _routineBg,
                  border: Border(top: BorderSide(color: _routineBorder)),
                ),
                child: SafeArea(
                  top: false,
                  child: SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton.icon(
                      key: const ValueKey('start-routine-workout'),
                      onPressed: () => _startWorkout(context),
                      style: FilledButton.styleFrom(
                        backgroundColor: _routineGreen,
                        foregroundColor: _routineBg,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(28)),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: Text(context.uiText('Start workout'),
                          style: _routineText(
                              size: 14,
                              color: _routineBg,
                              weight: FontWeight.w700)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditableSet {
  _EditableSet({
    required double weight,
    required int reps,
    this.completed = false,
    this.effort,
    int? durationSeconds,
  })  : weightController =
            WorkoutWeightController(weight, WorkoutWeightUnit.lb),
        repsController = TextEditingController(text: '${reps > 0 ? reps : 10}'),
        minutesController = TextEditingController(
            text: formatWorkoutNumber((durationSeconds ?? 60) / 60));

  final WorkoutWeightController weightController;
  final TextEditingController repsController;
  final TextEditingController minutesController;
  bool completed;
  int? effort;

  void dispose() {
    weightController.dispose();
    repsController.dispose();
    minutesController.dispose();
  }
}

class _ActiveExercise {
  _ActiveExercise(this.exercise)
      : sets = exercise.plannedSets
            .map((target) => _EditableSet(
                weight: target.weightKg,
                reps: target.reps,
                durationSeconds: target.durationSeconds))
            .toList(),
        isTimed = exercise.plannedSets.any((set) => set.isTimed);

  final RoutineExercise exercise;
  final List<_EditableSet> sets;
  bool isTimed;

  void dispose() {
    for (final set in sets) {
      set.dispose();
    }
  }
}

class ActiveWorkoutWidget extends StatefulWidget {
  const ActiveWorkoutWidget({super.key, required this.routine, this.now});

  final WorkoutRoutine routine;
  final DateTime Function()? now;

  @override
  State<ActiveWorkoutWidget> createState() => _ActiveWorkoutWidgetState();
}

class _ActiveWorkoutWidgetState extends State<ActiveWorkoutWidget>
    with WidgetsBindingObserver {
  late DateTime _startedAt;
  late final List<_ActiveExercise> _exercises;
  late String _historyId;
  Future<void> _pendingSave = Future<void>.value();
  bool _loading = true;
  bool _completedWorkout = false;
  Timer? _elapsedTimer;
  Timer? _restTimer;
  int _elapsedSeconds = 0;
  int _restSeconds = 0;
  DateTime? _restEndsAt;
  String _restExercise = '';

  /// The system already has the alert for this rest, so do not repeat it.
  bool _restAlertScheduled = false;
  bool _offerLockedAlert = false;
  Map<String, int> _restByExercise = const {};

  /// The set just completed, while we ask how hard it was.
  _EditableSet? _setToRate;
  List<WorkoutHistoryItem> _history = const [];
  bool _finishing = false;
  WorkoutWeightUnit _unit = WorkoutWeightUnit.lb;

  void _changeUnit(WorkoutWeightUnit unit) {
    for (final exercise in _exercises) {
      for (final set in exercise.sets) {
        set.weightController.changeUnit(unit);
      }
    }
    setState(() => _unit = unit);
  }

  DateTime _now() => widget.now?.call() ?? DateTime.now();

  int _currentElapsedSeconds() {
    if (_completedWorkout || _finishing) return _elapsedSeconds;
    final seconds = _now().difference(_startedAt).inSeconds;
    return seconds < _elapsedSeconds ? _elapsedSeconds : seconds;
  }

  void _refreshElapsed() {
    if (!mounted || _loading) return;
    final seconds = _currentElapsedSeconds();
    if (seconds != _elapsedSeconds) setState(() => _elapsedSeconds = seconds);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      unawaited(_handRestToSystem());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(RestAlerts.cancel());
      _refreshRest();
      _restAlertScheduled = false;
    }
    if (_loading || _finishing) return;
    _refreshElapsed();
    if (!_completedWorkout && state != AppLifecycleState.resumed) _queueSave();
  }

  /// Explanation videos for exercises of a training-plan day, by name.
  Map<String, String> _videoUrls = const {};
  Set<String> _guideKeys = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startedAt = _now();
    _historyId = 'workout-${_startedAt.microsecondsSinceEpoch}';
    WorkoutRoutineStore.setReminderWorkoutOpen(true);
    _exercises = widget.routine.exercises
        .map((exercise) => _ActiveExercise(exercise))
        .toList();
    unawaited(_loadProgress());
    unawaited(_loadExerciseVideos());
    unawaited(_loadExerciseGuides());
    unawaited(_loadTraining());
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _refreshElapsed();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WorkoutRoutineStore.setReminderWorkoutOpen(false);
    _elapsedTimer?.cancel();
    _restTimer?.cancel();
    if (!_loading && !_completedWorkout && !_finishing) _queueSave();
    for (final exercise in _exercises) {
      exercise.dispose();
    }
    super.dispose();
  }

  Future<void> _loadExerciseGuides() async {
    final keys = await _loadGuideKeys(widget.routine);
    if (mounted && keys.isNotEmpty) setState(() => _guideKeys = keys);
  }

  Future<void> _loadTraining() async {
    final history = await WorkoutRoutineStore.loadHistory();
    final rest = await WorkoutRoutineStore.loadRestSeconds();
    final offer = !await WorkoutRoutineStore.restAlertAsked() &&
        !await RestAlerts.worksWhenLocked();
    if (!mounted) return;
    setState(() {
      _history = history;
      _restByExercise = rest;
      _offerLockedAlert = offer;
    });
  }

  List<ExerciseSession> _earlierSessions(_ActiveExercise exercise) =>
      exerciseSessions(_history, exercise.exercise.name,
              before: _startedAt, excludeId: _historyId)
          .where((session) => session.isTimed == exercise.isTimed)
          .toList(growable: false);

  bool _isRecord(_ActiveExercise exercise, _EditableSet set,
      List<ExerciseSession> earlier) {
    if (!set.completed) return false;
    final done = CompletedSet(
      weightKg: exercise.isTimed ? 0 : set.weightController.kilograms ?? 0,
      reps: exercise.isTimed ? 0 : int.tryParse(set.repsController.text) ?? 0,
      durationSeconds: exercise.isTimed
          ? workoutDurationFromMinutes(set.minutesController.text)
          : null,
      completed: true,
    );
    return exerciseRecord(exercise.exercise.name,
            ExerciseSession(date: _startedAt, sets: [done]), earlier) !=
        null;
  }

  Future<void> _loadExerciseVideos() async {
    final urls = <String, String>{};
    for (final exercise in widget.routine.exercises) {
      final url = await WorkoutRoutineStore.exerciseVideoUrl(
          widget.routine.id, exercise.name);
      if (url != null) urls[exercise.name] = url;
    }
    if (mounted && urls.isNotEmpty) setState(() => _videoUrls = urls);
  }

  Future<void> _loadProgress() async {
    final state = await WorkoutRoutineStore.loadWorkoutState(
        widget.routine.id, _startedAt);
    if (!mounted) return;
    final saved = state?.workout;
    if (saved != null) {
      _startedAt = saved.startedAt;
      _historyId = saved.id;
      _completedWorkout = state!.completed;
      if (_completedWorkout) WorkoutRoutineStore.setReminderWorkoutOpen(false);
      final templates = List<RoutineExercise>.from(widget.routine.exercises);
      for (final exercise in _exercises) {
        exercise.dispose();
      }
      _exercises.clear();
      // The saved session is authoritative, including exercises removed from it.
      for (final completed in saved.exercises) {
        if (completed.sets.isEmpty) continue;
        final index =
            templates.indexWhere((item) => item.name == completed.name);
        final template = index >= 0
            ? templates.removeAt(index)
            : RoutineExercise(
                name: completed.name, setCount: completed.sets.length);
        final active = _ActiveExercise(template);
        active.isTimed = completed.sets.any((set) => set.isTimed);
        for (final set in active.sets) {
          set.dispose();
        }
        active.sets
          ..clear()
          ..addAll(completed.sets.map((set) => _EditableSet(
              weight: set.weightKg,
              reps: set.reps,
              durationSeconds: set.durationSeconds,
              completed: set.completed,
              effort: set.effort)
            ..weightController.changeUnit(_unit)));
        _exercises.add(active);
      }
      _elapsedSeconds = saved.durationSeconds;
    }
    _elapsedSeconds = _currentElapsedSeconds();
    if (_completedWorkout) _elapsedTimer?.cancel();
    // Persist the start even before the first set is edited or checked.
    if (!_completedWorkout) {
      _queueSave();
      await _pendingSave;
    }
    if (!mounted) return;
    setState(() => _loading = false);
  }

  WorkoutHistoryItem _snapshot() => WorkoutHistoryItem(
        id: _historyId,
        routineId: widget.routine.id,
        name: widget.routine.name,
        startedAt: _startedAt,
        durationSeconds: _currentElapsedSeconds(),
        exercises: _exercises
            .map((exercise) => CompletedExercise(
                  name: exercise.exercise.name,
                  sets: exercise.sets
                      .map((set) => CompletedSet(
                            weightKg: exercise.isTimed
                                ? 0
                                : set.weightController.kilograms ?? 0,
                            reps: exercise.isTimed
                                ? 0
                                : int.tryParse(set.repsController.text) ?? 0,
                            durationSeconds: exercise.isTimed
                                ? workoutDurationFromMinutes(
                                    set.minutesController.text)
                                : null,
                            completed: set.completed,
                            effort: set.completed ? set.effort : null,
                          ))
                      .toList(),
                ))
            .toList(),
      );

  void _queueSave() {
    final progress = _snapshot();
    final completed = _completedWorkout;
    _pendingSave = _pendingSave.catchError((_) {}).then((_) => completed
        ? WorkoutRoutineStore.saveHistory(progress)
        : WorkoutRoutineStore.saveWorkoutProgress(progress));
  }

  int _restFor(String exerciseName) =>
      _restByExercise[exerciseGuideKey(exerciseName)] ??
      WorkoutRoutineStore.defaultRestSeconds;

  void _startRest(_ActiveExercise exercise) {
    final seconds = _restFor(exercise.exercise.name);
    setState(_stopRest);
    if (seconds <= 0) return;
    setState(() {
      _restExercise = exercise.exercise.name;
      _restSeconds = seconds;
      _restEndsAt = DateTime.now().add(Duration(seconds: seconds));
    });
    _restTimer =
        Timer.periodic(const Duration(seconds: 1), (_) => _refreshRest());
  }

  /// Counts from the clock, so the time spent with the phone locked counts.
  void _refreshRest() {
    final endsAt = _restEndsAt;
    if (!mounted || endsAt == null) return;
    final left = endsAt.difference(DateTime.now());
    if (left > Duration.zero) {
      final seconds = (left.inMilliseconds / 1000).ceil();
      if (seconds != _restSeconds) setState(() => _restSeconds = seconds);
      return;
    }
    final alreadyAlerted = _restAlertScheduled;
    setState(() {
      _stopRest();
      _setToRate = null;
    });
    // A rest that ended long ago needs no late sound.
    if (alreadyAlerted || left.inSeconds < -3) return;
    HapticFeedback.heavyImpact();
    unawaited(RestAlerts.showNow(context.uiText('Rest is over'),
        context.uiText('Time for your next set: {0}', [_restExercise])));
  }

  void _stopRest() {
    _restTimer?.cancel();
    _restEndsAt = null;
    _restSeconds = 0;
    _restAlertScheduled = false;
  }

  void _changeRest(int seconds) {
    final endsAt = _restEndsAt;
    if (endsAt == null) return;
    final now = DateTime.now();
    final latest = now.add(const Duration(minutes: 10));
    final next = endsAt.add(Duration(seconds: seconds));
    if (!next.isAfter(now)) {
      setState(() {
        _stopRest();
        _setToRate = null;
      });
      return;
    }
    _restEndsAt = next.isAfter(latest) ? latest : next;
    _refreshRest();
  }

  Future<void> _handRestToSystem() async {
    final endsAt = _restEndsAt;
    if (endsAt == null || !mounted) return;
    final scheduled = await RestAlerts.schedule(
      remaining: endsAt.difference(DateTime.now()),
      title: context.uiText('Rest is over'),
      body: context.uiText('Time for your next set: {0}', [_restExercise]),
      countdownTitle: context.uiText('Rest'),
    );
    // Back in the app before the system answered: the app alerts by itself.
    if (!mounted ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      await RestAlerts.cancel();
      return;
    }
    if (_restEndsAt == endsAt) _restAlertScheduled = scheduled;
  }

  Future<void> _chooseRest(String exerciseName) async {
    final current = _restFor(exerciseName);
    final seconds = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: _routineSurface,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.uiText('Rest between sets'),
                  style: _routineText(size: 17, weight: FontWeight.w700)),
              Text(exerciseName,
                  style: _routineText(size: 12, color: _routineMuted)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 9,
                runSpacing: 9,
                children: [
                  for (final option in _restOptions)
                    ChoiceChip(
                      key: ValueKey('rest-option-$option'),
                      label: Text(option == 0
                          ? context.uiText('Off')
                          : workoutDurationLabel(option)),
                      selected: option == current,
                      showCheckmark: false,
                      onSelected: (_) => Navigator.pop(context, option),
                      backgroundColor: _routineBg,
                      selectedColor: _routineGreen,
                      side: const BorderSide(color: _routineBorder),
                      labelStyle: _routineText(
                          size: 13,
                          color: option == current ? _routineBg : Colors.white,
                          weight: FontWeight.w600),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (seconds == null || !mounted) return;
    final key = exerciseGuideKey(exerciseName);
    setState(() => _restByExercise = {..._restByExercise, key: seconds});
    await WorkoutRoutineStore.saveRestSeconds(key, seconds);
  }

  Future<void> _chooseEffort(_EditableSet set) async {
    final effort = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: _routineSurface,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.uiText('How hard was that set?'),
                  style: _routineText(size: 17, weight: FontWeight.w700)),
              const SizedBox(height: 14),
              _effortChoices(
                  set.effort, (value) => Navigator.pop(context, value)),
            ],
          ),
        ),
      ),
    );
    if (effort != null && mounted) _rateSet(set, effort);
  }

  void _rateSet(_EditableSet set, int effort) {
    setState(() {
      set.effort = effort;
      if (_setToRate == set) _setToRate = null;
    });
    _queueSave();
  }

  Widget _effortChoices(int? selected, ValueChanged<int> onSelected) => Row(
        children: [
          for (final (index, label) in workoutEffortLabels.indexed)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: index == 0 ? 0 : 7),
                child: OutlinedButton(
                  key: ValueKey('effort-${index + 1}'),
                  onPressed: () => onSelected(index + 1),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    backgroundColor:
                        selected == index + 1 ? _routineGreen : _routineBg,
                    side: const BorderSide(color: _routineBorder),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: FittedBox(
                    child: Text(context.uiText(label),
                        style: _routineText(
                            size: 12,
                            color: selected == index + 1
                                ? _routineBg
                                : Colors.white,
                            weight: FontWeight.w600)),
                  ),
                ),
              ),
            ),
        ],
      );

  void _toggleSet(_ActiveExercise exercise, _EditableSet set) {
    if (!set.completed &&
        (exercise.isTimed
            ? workoutDurationFromMinutes(set.minutesController.text) == null
            : set.weightController.kilograms == null ||
                (int.tryParse(set.repsController.text) ?? 0) < 1)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              context.uiText('Enter valid set values before completing it.'))));
      return;
    }
    setState(() {
      set.completed = !set.completed;
      if (set.completed) {
        _setToRate = set;
      } else {
        set.effort = null;
        if (_setToRate == set) _setToRate = null;
      }
    });
    _queueSave();
    if (set.completed) _startRest(exercise);
  }

  void _removeSet(_ActiveExercise exercise, int index) {
    if (exercise.sets.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text(context.uiText('An exercise needs at least one set.'))),
      );
      return;
    }
    final removed = exercise.sets.removeAt(index);
    if (_setToRate == removed) _setToRate = null;
    removed.dispose();
    setState(() {});
    _queueSave();
  }

  Future<void> _closeWorkout() async {
    if (_finishing || _loading) return;
    if (!_completedWorkout) _queueSave();
    await _pendingSave;
    if (mounted) Navigator.pop(context, false);
  }

  Future<void> _addExercise() async {
    final selected = await showWorkoutExerciseLibrary(
      context,
      excluded: _exercises.map((item) => item.exercise.name),
    );
    if (selected == null || !mounted) return;
    final active =
        _ActiveExercise(RoutineExercise(name: selected, setCount: 3));
    for (final set in active.sets) {
      set.weightController.changeUnit(_unit);
    }
    setState(() => _exercises.add(active));
    _queueSave();
  }

  Future<void> _removeExercise(_ActiveExercise exercise) async {
    final remove =
        await _confirmExerciseRemoval(context, exercise.exercise.name);
    if (remove != true || !mounted) return;
    setState(() {
      _exercises.remove(exercise);
      if (exercise.sets.contains(_setToRate)) _setToRate = null;
    });
    // Let the current TextFields unmount before disposing their controllers.
    WidgetsBinding.instance.addPostFrameCallback((_) => exercise.dispose());
    _queueSave();
  }

  Future<void> _finish() async {
    if (_finishing || _loading) return;
    if (_exercises.any((exercise) => exercise.sets.any((set) => exercise.isTimed
        ? workoutDurationFromMinutes(set.minutesController.text) == null
        : set.weightController.kilograms == null ||
            (int.tryParse(set.repsController.text) ?? 0) < 1))) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text(context.uiText('Check the set values before finishing.'))));
      return;
    }
    final duration = _currentElapsedSeconds();
    setState(() {
      _elapsedSeconds = duration;
      _finishing = true;
    });
    final history = _snapshot();
    try {
      await _pendingSave;
      await WorkoutRoutineStore.saveHistory(history);
      WorkoutRoutineStore.setReminderWorkoutOpen(false);
      _completedWorkout = true;
      _elapsedTimer?.cancel();
      await WorkoutRoutineStore.clearWorkoutProgress(widget.routine.id);
    } catch (_) {
      if (mounted) {
        setState(() => _finishing = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(context
              .uiText('Could not save the workout. Please try Finish again.')),
        ));
      }
      return;
    }
    _stopRest();
    _setToRate = null;
    if (!mounted) return;
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      settings: const RouteSettings(name: 'workout-summary'),
      builder: (_) => WorkoutSummaryWidget(history: history),
    ));
    // The session was saved before opening the summary. Back and Done
    // both return to the calendar so it can refresh from saved history.
    if (mounted) Navigator.pop(context, true);
  }

  Widget _numberField(
    TextEditingController controller,
    String label, {
    Key? fieldKey,
  }) {
    return SizedBox(
      width: 62,
      height: 40,
      child: TextField(
        key: fieldKey,
        controller: controller,
        onChanged: (_) => _queueSave(),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.center,
        style: _routineText(size: 13, weight: FontWeight.w700),
        decoration: InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 11),
          filled: true,
          fillColor: const Color(0xFF111111),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _routineBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _routineBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _routineGreen),
          ),
          semanticCounterText: context.uiText(label),
        ),
      ),
    );
  }

  Widget _exerciseCard(_ActiveExercise activeExercise) {
    final exercise = activeExercise.exercise;
    final earlier = _earlierSessions(activeExercise);
    final rest = _restFor(exercise.name);
    return Container(
      key: ValueKey('active-exercise-${exercise.name}'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 9),
      decoration: BoxDecoration(
        color: _routineSurface,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: _routineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(exercise.name,
                    style: _routineText(
                        size: 14,
                        color: _routineGreen,
                        weight: FontWeight.w700)),
              ),
              Text(context.uiText('{0} sets', [activeExercise.sets.length]),
                  style: _routineText(size: 10, color: _routineMuted)),
              IconButton(
                key: ValueKey('remove-active-exercise-${exercise.name}'),
                tooltip: context.uiText('Remove exercise'),
                onPressed:
                    _finishing ? null : () => _removeExercise(activeExercise),
                icon: const Icon(Icons.close_rounded,
                    color: Color(0xFFF07474), size: 20),
              ),
            ],
          ),
          Transform.translate(
            // Line the first icon up with the exercise name.
            offset: const Offset(-8, 0),
            child: Wrap(
              runSpacing: 4,
              children: [
                if (_videoUrls[exercise.name] != null)
                  ExerciseVideoButton(
                    key: ValueKey('exercise-video-${exercise.name}'),
                    onPressed: () => showExerciseVideo(
                      context,
                      exerciseName: exercise.name,
                      videoUrl: _videoUrls[exercise.name]!,
                      subtitle: widget.routine.name,
                    ),
                  )
                else if (_guideKeys.contains(exerciseGuideKey(exercise.name)))
                  ExerciseVideoButton(
                    key: ValueKey('exercise-guide-${exercise.name}'),
                    icon: Icons.menu_book_rounded,
                    onPressed: () =>
                        _openGuide(context, widget.routine, exercise.name),
                  ),
                ExerciseVideoButton(
                  key: ValueKey('exercise-rest-${exercise.name}'),
                  icon: Icons.timer_outlined,
                  label: context.uiText('Rest {0}', [
                    rest == 0
                        ? context.uiText('Off')
                        : workoutDurationLabel(rest)
                  ]),
                  onPressed: () => _chooseRest(exercise.name),
                ),
                ExerciseVideoButton(
                  key: ValueKey('exercise-progress-${exercise.name}'),
                  icon: Icons.show_chart_rounded,
                  label: 'Progress',
                  onPressed: () => openExerciseProgress(context, exercise.name),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            key: ValueKey('active-tracking-${exercise.name}'),
            segments: [
              ButtonSegment(value: false, label: Text(context.uiText('Reps'))),
              ButtonSegment(value: true, label: Text(context.uiText('Time')))
            ],
            selected: {activeExercise.isTimed},
            showSelectedIcon: false,
            onSelectionChanged: (value) {
              setState(() {
                activeExercise.isTimed = value.single;
                for (final set in activeExercise.sets) {
                  set.completed = false;
                  set.effort = null;
                }
                _setToRate = null;
              });
              _queueSave();
            },
            style: SegmentedButton.styleFrom(
                foregroundColor: _routineMuted,
                selectedForegroundColor: _routineBg,
                selectedBackgroundColor: _routineGreen,
                textStyle: _routineText(size: 11)),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              SizedBox(
                  width: 34,
                  child: Text(context.uiText('SET'),
                      style: _routineText(size: 9, color: _routineMuted))),
              Expanded(
                child: Text(context.uiText('PREVIOUS'),
                    style: _routineText(size: 9, color: _routineMuted)),
              ),
              if (!activeExercise.isTimed)
                SizedBox(
                  width: 70,
                  child: Text(_unit.name.toUpperCase(),
                      textAlign: TextAlign.center,
                      style: _routineText(size: 9, color: _routineMuted)),
                ),
              SizedBox(
                width: 70,
                child: Text(
                    activeExercise.isTimed ? 'MIN' : context.uiText('REPS'),
                    textAlign: TextAlign.center,
                    style: _routineText(size: 9, color: _routineMuted)),
              ),
              const SizedBox(width: 32),
              const SizedBox(width: 38),
            ],
          ),
          const SizedBox(height: 3),
          ...activeExercise.sets.asMap().entries.map((entry) {
            final set = entry.value;
            // What was really done last time, not what the plan asks for.
            final last =
                earlier.isEmpty || entry.key >= earlier.last.sets.length
                    ? null
                    : earlier.last.sets[entry.key];
            final previous = last == null
                ? '—'
                : last.isTimed
                    ? workoutMinutesLabel(last.durationSeconds!)
                    : last.weightKg == 0
                        ? '× ${last.reps}'
                        : '${formatWorkoutNumber((_unit.fromKg(last.weightKg) * 10).round() / 10)}×${last.reps}';
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 34,
                    child: Text('${entry.key + 1}',
                        textAlign: TextAlign.center,
                        style: _routineText(size: 12, weight: FontWeight.w700)),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(previous,
                                  key: ValueKey(
                                      'previous-${exercise.name}-${entry.key + 1}'),
                                  style: _routineText(
                                      size: 11, color: _routineMuted)),
                            ),
                            if (_isRecord(activeExercise, set, earlier))
                              Padding(
                                padding: const EdgeInsets.only(left: 4),
                                child: Icon(Icons.emoji_events_rounded,
                                    key: ValueKey(
                                        'record-${exercise.name}-${entry.key + 1}'),
                                    semanticLabel: context.uiText('New record'),
                                    color: _recordGold,
                                    size: 15),
                              ),
                          ],
                        ),
                        if (set.completed)
                          InkWell(
                            key: ValueKey(
                                'set-effort-${exercise.name}-${entry.key + 1}'),
                            onTap: () => _chooseEffort(set),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Text(
                                  context.uiText(
                                      workoutEffortLabel(set.effort) ??
                                          'Rate effort'),
                                  style: _routineText(
                                      size: 10,
                                      color: _routineGreen,
                                      weight: FontWeight.w600)),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (!activeExercise.isTimed)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: _numberField(
                        set.weightController,
                        'Weight',
                        fieldKey: ValueKey(
                            'active-set-weight-${exercise.name}-${entry.key + 1}'),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: _numberField(
                      activeExercise.isTimed
                          ? set.minutesController
                          : set.repsController,
                      activeExercise.isTimed ? 'Minutes' : 'Repetitions',
                      fieldKey: ValueKey(
                          'active-set-${activeExercise.isTimed ? 'minutes' : 'reps'}-${exercise.name}-${entry.key + 1}'),
                    ),
                  ),
                  SizedBox(
                    width: 32,
                    child: IconButton(
                      key: ValueKey(
                          'delete-set-${exercise.name}-${entry.key + 1}'),
                      tooltip: context.uiText('Delete set'),
                      constraints:
                          const BoxConstraints.tightFor(width: 30, height: 30),
                      padding: EdgeInsets.zero,
                      onPressed: activeExercise.sets.length <= 1
                          ? null
                          : () => _removeSet(activeExercise, entry.key),
                      icon: const Icon(Icons.delete_outline_rounded, size: 17),
                      color: const Color(0xFFFF6B6B),
                      disabledColor: const Color(0xFF424242),
                    ),
                  ),
                  SizedBox(
                    width: 38,
                    child: IconButton(
                      key: ValueKey(
                          'complete-${exercise.name}-${entry.key + 1}'),
                      tooltip: set.completed
                          ? context.uiText('Set complete')
                          : context.uiText('Complete set'),
                      padding: EdgeInsets.zero,
                      onPressed: () => _toggleSet(activeExercise, set),
                      icon: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: set.completed
                              ? _routineGreen
                              : const Color(0xFF171717),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                              color: set.completed
                                  ? _routineGreen
                                  : const Color(0xFF353535)),
                        ),
                        child: Icon(Icons.check_rounded,
                            size: 17,
                            color: set.completed
                                ? _routineBg
                                : const Color(0xFF4D4D4D)),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 5),
          SizedBox(
            width: double.infinity,
            height: 40,
            child: TextButton(
              key: ValueKey('add-set-${exercise.name}'),
              onPressed: () {
                final lastTarget = exercise.plannedSets.last;
                final added = _EditableSet(
                    weight: lastTarget.weightKg,
                    reps: lastTarget.reps,
                    durationSeconds: lastTarget.durationSeconds)
                  ..weightController.changeUnit(_unit);
                setState(() => activeExercise.sets.add(added));
                _queueSave();
              },
              style: TextButton.styleFrom(
                backgroundColor: const Color(0xFF191919),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              child: Text(context.uiText('+ Add set'),
                  style: _routineText(
                      size: 11, color: Colors.white, weight: FontWeight.w600)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _restBar() {
    return Positioned(
      left: 16,
      right: 16,
      bottom: 12,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: const Color(0xFF171717),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _routineBorder),
          boxShadow: const [
            BoxShadow(color: Color(0x99000000), blurRadius: 18)
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_setToRate case final set?) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(context.uiText('How hard was that set?'),
                        style: _routineText(size: 12, color: _routineMuted)),
                  ),
                  if (_restSeconds <= 0)
                    IconButton(
                      key: const ValueKey('close-effort'),
                      tooltip: context.uiText('Close'),
                      onPressed: () => setState(() => _setToRate = null),
                      icon: const Icon(Icons.close_rounded,
                          color: _routineMuted, size: 19),
                    ),
                ],
              ),
              const SizedBox(height: 7),
              _effortChoices(set.effort, (value) => _rateSet(set, value)),
            ],
            if (_setToRate != null && _restSeconds > 0)
              const SizedBox(height: 8),
            if (_restSeconds > 0) _restControls(),
            if (_restSeconds > 0 && _offerLockedAlert && _setToRate == null)
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      key: const ValueKey('enable-locked-rest-alert'),
                      onPressed: () {
                        _dismissLockedAlertOffer();
                        unawaited(RestAlerts.openLockedPhoneSetting());
                      },
                      child: Text(
                          context.uiText(
                              'Turn on the sound for when the phone is locked'),
                          style: _routineText(
                              size: 11,
                              color: _routineGreen,
                              weight: FontWeight.w600)),
                    ),
                  ),
                  IconButton(
                    tooltip: context.uiText('Close'),
                    onPressed: _dismissLockedAlertOffer,
                    icon: const Icon(Icons.close_rounded,
                        color: _routineMuted, size: 18),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  void _dismissLockedAlertOffer() {
    setState(() => _offerLockedAlert = false);
    unawaited(WorkoutRoutineStore.markRestAlertAsked());
  }

  Widget _restControls() => Row(
        children: [
          TextButton(
            key: const ValueKey('rest-minus-15'),
            style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 6)),
            onPressed: () => _changeRest(-15),
            child: Text('−15',
                style: _routineText(size: 13, weight: FontWeight.w700)),
          ),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(context.uiText('REST'),
                      style: _routineText(size: 9, color: _routineMuted)),
                  Text(workoutDurationLabel(_restSeconds),
                      style: _routineText(
                          size: 22,
                          color: _routineGreen,
                          weight: FontWeight.w700,
                          height: 1.05)),
                ],
              ),
            ),
          ),
          TextButton(
            key: const ValueKey('rest-plus-15'),
            style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 6)),
            onPressed: () => _changeRest(15),
            child: Text('+15',
                style: _routineText(size: 13, weight: FontWeight.w700)),
          ),
          FilledButton(
            key: const ValueKey('skip-rest'),
            onPressed: () => setState(() {
              _stopRest();
              _setToRate = null;
            }),
            style: FilledButton.styleFrom(
              backgroundColor: _routineGreen,
              foregroundColor: _routineBg,
              padding: const EdgeInsets.symmetric(horizontal: 17),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13)),
            ),
            child: Text(context.uiText('Skip'),
                style: _routineText(
                    size: 11, color: _routineBg, weight: FontWeight.w700)),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
          textScaler: media.textScaler.clamp(maxScaleFactor: 1.25)),
      child: Scaffold(
        backgroundColor: _routineBg,
        body: SafeArea(
          child: Column(
            children: [
              Container(
                height: 68,
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: _routineBorder)),
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: context.uiText('Save and close'),
                      onPressed: _loading || _finishing ? null : _closeWorkout,
                      icon: const Icon(Icons.close_rounded,
                          color: Colors.white, size: 25),
                    ),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(workoutDurationLabel(_elapsedSeconds),
                              key: const ValueKey('workout-elapsed-time'),
                              style: _routineText(
                                  size: 18,
                                  color: _routineGreen,
                                  weight: FontWeight.w700,
                                  height: 1.05)),
                          Text(widget.routine.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  _routineText(size: 10, color: _routineMuted)),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 9),
                      child: FilledButton(
                        key: const ValueKey('finish-workout'),
                        onPressed: _loading || _finishing ? null : _finish,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF1D4A30),
                          disabledBackgroundColor: const Color(0xFF1A2F22),
                          foregroundColor: _routineGreen,
                          padding: const EdgeInsets.symmetric(horizontal: 17),
                        ),
                        child: Text(
                            _finishing
                                ? context.uiText('Saving…')
                                : context.uiText('Finish'),
                            style: _routineText(
                                size: 11,
                                color: _routineGreen,
                                weight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    if (_loading)
                      const Center(child: CircularProgressIndicator())
                    else
                      AbsorbPointer(
                        absorbing: _finishing,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 190),
                          children: [
                            WorkoutUnitSelector(onChanged: _changeUnit),
                            const SizedBox(height: 12),
                            ..._exercises.map(_exerciseCard),
                            OutlinedButton.icon(
                              key: const ValueKey('active-add-exercise'),
                              onPressed: _addExercise,
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                                side: const BorderSide(color: _routineBorder),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15)),
                              ),
                              icon: const Icon(Icons.add_rounded,
                                  color: _routineGreen, size: 18),
                              label: Text(context.uiText('Add exercise'),
                                  style: _routineText(
                                      size: 12,
                                      color: _routineGreen,
                                      weight: FontWeight.w700)),
                            ),
                          ],
                        ),
                      ),
                    if (_restSeconds > 0 || _setToRate != null) _restBar(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WorkoutSummaryWidget extends StatefulWidget {
  const WorkoutSummaryWidget({super.key, required this.history});

  final WorkoutHistoryItem history;

  @override
  State<WorkoutSummaryWidget> createState() => _WorkoutSummaryWidgetState();
}

class _WorkoutSummaryWidgetState extends State<WorkoutSummaryWidget> {
  WorkoutHistoryItem get history => widget.history;
  WorkoutWeightUnit _unit = WorkoutWeightUnit.lb;
  List<ExerciseRecord> _records = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_loadRecords());
  }

  Future<void> _loadRecords() async {
    final records =
        workoutRecords(await WorkoutRoutineStore.loadHistory(), history);
    if (mounted && records.isNotEmpty) setState(() => _records = records);
  }

  Widget _recordRow(ExerciseRecord record) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(record.exercise,
                      style: _routineText(size: 13, weight: FontWeight.w600)),
                  Text(
                      context.uiText(switch (record.kind) {
                        ExerciseRecordKind.weight => 'Top weight',
                        ExerciseRecordKind.oneRepMax => 'Est. 1RM',
                        ExerciseRecordKind.reps => 'Most reps',
                        ExerciseRecordKind.time => 'Longest time',
                      }),
                      style: _routineText(size: 11, color: _routineMuted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(exerciseRecordValue(record.kind, record.value, _unit),
                    style: _routineText(size: 14, weight: FontWeight.w700)),
                Text(
                    context.uiText('Before: {0}', [
                      exerciseRecordValue(record.kind, record.previous, _unit)
                    ]),
                    style: _routineText(size: 11, color: _routineMuted)),
              ],
            ),
          ],
        ),
      );

  Widget _recordsCard() => Container(
        key: const ValueKey('workout-records'),
        margin: const EdgeInsets.only(top: 18),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF1D1910),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: const Color(0xFF5B4A1F)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.emoji_events_rounded,
                    color: _recordGold, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(context.uiText('New records'),
                      style: _routineText(size: 14, weight: FontWeight.w700)),
                ),
              ],
            ),
            for (final record in _records) _recordRow(record),
          ],
        ),
      );

  Future<void> _share(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => SendPostWidget(workout: history.toJson()),
      );

  Widget _summaryMetric(String label, String value) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
          decoration: BoxDecoration(
            color: _routineSurface,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: _routineBorder),
          ),
          child: Column(
            children: [
              Text(context.uiText(label),
                  style: _routineText(size: 10, color: _routineMuted)),
              const SizedBox(height: 5),
              Text(value,
                  textAlign: TextAlign.center,
                  style: _routineText(size: 19, weight: FontWeight.w700)),
            ],
          ),
        ),
      );

  String _setResult(CompletedSet set) {
    if (set.isTimed) return workoutMinutesLabel(set.durationSeconds!);
    final reps = context.uiText('{0} reps', [set.reps]);
    if (set.weightKg <= 0) return reps;
    return '${_unit.format(set.weightKg)} ${_unit.name} × $reps';
  }

  Widget _loggedExercise(CompletedExercise exercise) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _routineSurface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _routineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(exercise.name,
              style: _routineText(size: 14, weight: FontWeight.w700)),
          for (final (index, set) in exercise.sets.indexed)
            if (set.completed)
              Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_rounded,
                        size: 15, color: _routineGreen),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                          [
                            context.uiText('Set {0}', [index + 1]),
                            if (workoutEffortLabel(set.effort)
                                case final effort?)
                              context.uiText(effort),
                          ].join(' · '),
                          style: _routineText(size: 12, color: _routineMuted)),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(_setResult(set),
                          textAlign: TextAlign.end,
                          style:
                              _routineText(size: 12, weight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _actions(BuildContext context) => SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 10, 20, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton(
              key: const ValueKey('workout-summary-done'),
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                backgroundColor: _routineGreen,
                foregroundColor: _routineBg,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(25)),
              ),
              child: Text(context.uiText('Done'),
                  style: _routineText(
                      size: 14, color: _routineBg, weight: FontWeight.w700)),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('share-workout'),
              onPressed: () => _share(context),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                side: const BorderSide(color: _routineBorder),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(23)),
              ),
              icon: const Icon(Icons.ios_share_rounded,
                  color: Colors.white, size: 18),
              label: Text(context.uiText('Share workout'),
                  style: _routineText(size: 13, weight: FontWeight.w600)),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(history.startedAt.toLocal());
    return MediaQuery(
      data: media.copyWith(
          textScaler: media.textScaler.clamp(maxScaleFactor: 1.3)),
      child: Scaffold(
        backgroundColor: _routineBg,
        bottomNavigationBar: _actions(context),
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: WorkoutUnitSelector(
                    onChanged: (unit) => setState(() => _unit = unit)),
              ),
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 55,
                  height: 55,
                  decoration: const BoxDecoration(
                      color: _routineGreen, shape: BoxShape.circle),
                  child: const Icon(Icons.check_rounded,
                      color: _routineBg, size: 32),
                ),
              ),
              const SizedBox(height: 10),
              Text(context.uiText('Workout complete'),
                  textAlign: TextAlign.center,
                  style: _routineText(size: 23, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('${history.name} · $date',
                  textAlign: TextAlign.center,
                  style: _routineText(size: 13, color: _routineMuted)),
              const SizedBox(height: 18),
              Row(
                children: [
                  _summaryMetric('Duration',
                      workoutDurationLabel(history.durationSeconds)),
                  const SizedBox(width: 9),
                  _summaryMetric('Total volume',
                      '${_unit.fromKg(history.totalVolume).round()} ${_unit.name}'),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  _summaryMetric('Sets done', '${history.setsDone}'),
                  const SizedBox(width: 9),
                  _summaryMetric('Exercises', '${history.exercisesDone}'),
                ],
              ),
              if (history.timedSeconds > 0) ...[
                const SizedBox(height: 9),
                Row(children: [
                  _summaryMetric(
                      'Timed work', workoutDurationLabel(history.timedSeconds)),
                ]),
              ],
              if (_records.isNotEmpty) _recordsCard(),
              const SizedBox(height: 18),
              Text(context.uiText('Logged exercises'),
                  style: _routineText(size: 15, weight: FontWeight.w700)),
              if (history.exercisesDone == 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      context
                          .uiText('No sets were checked off in this workout.'),
                      style: _routineText(size: 12, color: _routineMuted)),
                ),
              for (final exercise in history.exercises)
                if (exercise.sets.any((set) => set.completed))
                  _loggedExercise(exercise),
            ],
          ),
        ),
      ),
    );
  }
}
