import '/flutter_flow/app_localization.dart';
import 'dart:async';

import '/components/first_run/bubble_tour.dart';
import '/components/first_run/tour_anchor.dart';
import '/ai_workout/coach_home/coach_section_switcher.dart';
import '/ai_workout/coach_events/event_details_sheet.dart';
import '/ai_workout/starter_plan/starter_plan_service.dart';
import '/auth/firebase_auth/auth_util.dart';
import '/backend/supabase/repositories/training_repository.dart';
import '/backend/supabase/repositories/coach_plan_repository.dart';
import '/components/nav_bar/nav_bar_widget.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/index.dart';
import '/workout/plans/training_plan_schedule.dart';
import '/workout/plans/training_plan_service.dart';
import '/workout/plans/training_plans_widget.dart';
import '/workout/progress/exercise_progress_widget.dart';
import '/workout/routines/workout_routine_flow.dart';
import '/workout/routines/workout_routine_models.dart';
import '/workout/routines/workout_routine_store.dart';
import '/workout/routines/workout_unit_selector.dart';
import '/workout/routines/workout_units.dart';
import 'package:flutter/material.dart';
import 'training_home_model.dart';
export 'training_home_model.dart';

class TrainingHomeWidget extends StatefulWidget {
  const TrainingHomeWidget({
    super.key,
    this.trainingsLoader,
    this.initialDate,
    this.initialRoutineId,
  });

  final Future<List<Training>> Function()? trainingsLoader;
  final DateTime? initialDate;
  final String? initialRoutineId;

  static String routeName = 'trainingHome';
  static String routePath = 'trainingHome';

  static Future<List<Training>>? _cachedTrainings;
  static String? _cachedUserId;

  static Future<void> warmUp() async {
    try {
      await Future.wait<dynamic>([
        _loadTrainings(),
        WorkoutRoutineStore.loadRoutines(),
        WorkoutRoutineStore.loadHistory(),
        WorkoutRoutineStore.loadSchedule(),
      ]);
    } catch (_) {
      // Startup remains usable when a remote feed is temporarily unavailable.
    }
  }

  static Future<List<Training>> _loadTrainings({bool refresh = false}) {
    final userId = currentUserUid;
    if (refresh || _cachedTrainings == null || _cachedUserId != userId) {
      _cachedUserId = userId;
      _cachedTrainings = TrainingRepository().feed(limit: 30);
    }
    return _cachedTrainings!;
  }

  @override
  State<TrainingHomeWidget> createState() => _TrainingHomeWidgetState();
}

class _TrainingHomeWidgetState extends State<TrainingHomeWidget> {
  late TrainingHomeModel _model;
  late Future<List<Training>> _trainingsFuture;
  late Future<List<WorkoutRoutine>> _routinesFuture;
  late Future<List<WorkoutHistoryItem>> _historyFuture;
  late Future<Map<String, List<String>>> _scheduleFuture;

  late DateTime _selectedDate;
  late DateTime _visibleWeekStart;

  int _tab = 0;
  final _routineSearchController = TextEditingController();
  String _routineQuery = '';
  int _routineLimit = 10;
  WorkoutWeightUnit _weightUnit = WorkoutWeightUnit.lb;

  static const _bg = Color(0xFF0B0B0B);
  static const _card = Color(0xFF141414);
  static const _border = Color(0xFF282828);
  static const _muted = Color(0xFF8B8B8B);
  static const _green = Color(0xFF1FE276);
  static const _flame = Color(0xFFFF8A3D);

  static const _weekdayShort = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun'
  ];

  @override
  void initState() {
    super.initState();
    _model = createModel(context, () => TrainingHomeModel());
    _trainingsFuture =
        widget.trainingsLoader?.call() ?? TrainingHomeWidget._loadTrainings();
    _routinesFuture = WorkoutRoutineStore.loadRoutines();
    _historyFuture = WorkoutRoutineStore.loadHistory();
    _scheduleFuture = WorkoutRoutineStore.loadSchedule();
    final now = widget.initialDate ?? DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day);
    _visibleWeekStart =
        _selectedDate.subtract(Duration(days: _selectedDate.weekday - 1));
    unawaited(_ensureStarterPlan());
    unawaited(_syncTrainingPlans());
    unawaited(_syncCoachPlans());
    if (widget.initialRoutineId != null) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _openReminderRoutine());
    }
  }

  Future<void> _openReminderRoutine() async {
    final id = widget.initialRoutineId;
    final date = WorkoutRoutineStore.dateKey(_selectedDate);
    final schedule = await _scheduleFuture;
    final routines = await _routinesFuture;
    final history = await _historyFuture;
    if (!mounted || !(schedule[date]?.contains(id) ?? false)) return;
    if (history.any((item) =>
        item.routineId == id &&
        WorkoutRoutineStore.dateKey(item.startedAt.toLocal()) == date)) return;
    for (final routine in routines) {
      if (routine.id != id) continue;
      final draft =
          await WorkoutRoutineStore.loadWorkoutState(routine.id, _selectedDate);
      if (mounted)
        await _openRoutine(routine,
            startImmediately: draft?.completed == false);
      break;
    }
  }

  @override
  void dispose() {
    _routineSearchController.dispose();
    _model.dispose();
    super.dispose();
  }

  TextStyle _text({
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

  Future<void> _refresh() async {
    try {
      await CoachPlanRepository().syncWorkouts();
    } catch (_) {
      // Previously imported routines remain available offline.
    }
    try {
      await StarterPlanService().ensureRequestedPlan();
    } catch (_) {
      // Pull-to-refresh still refreshes local workouts while AI is unavailable.
    }
    _trainingsFuture = widget.trainingsLoader?.call() ??
        TrainingHomeWidget._loadTrainings(refresh: true);
    _routinesFuture = WorkoutRoutineStore.loadRoutines();
    _historyFuture = WorkoutRoutineStore.loadHistory();
    _scheduleFuture = WorkoutRoutineStore.loadSchedule();
    setState(() {});
    await Future.wait<dynamic>([
      _trainingsFuture.catchError((_) => <Training>[]),
      _routinesFuture,
      _historyFuture,
      _scheduleFuture,
    ]);
  }

  Future<void> _syncCoachPlans() async {
    try {
      await CoachPlanRepository().syncWorkouts();
      if (mounted) await _refreshLocal();
    } catch (_) {
      // The existing local calendar is usable without a network connection.
    }
  }

  Future<void> _ensureStarterPlan() async {
    try {
      final plan = await StarterPlanService().ensureRequestedPlan();
      if (plan?.status == 'ready' && mounted) {
        await _refreshLocal();
        if (mounted) {
          unawaited(BubbleTour.showTipOnce(
              BubbleTour.planAddedTipId, BubbleTour.planAddedTip));
        }
      }
    } catch (_) {
      // Signup is never blocked by a temporary AI or network outage. A later
      // visit/pull-to-refresh retries the already-requested plan.
    }
  }

  /// Restores plans the user follows on a new device or after a reinstall.
  Future<void> _syncTrainingPlans() async {
    try {
      final changed = await TrainingPlanService().syncEnrollments();
      if (changed && mounted) await _refreshLocal();
    } catch (_) {
      // Offline or signed out: the local calendar stays as it is.
    }
  }

  Future<void> _openTrainingPlans() async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      settings: const RouteSettings(name: 'training-plans'),
      builder: (_) => const TrainingPlansWidget(),
    ));
    if (changed == true && mounted) await _refreshLocal();
  }

  Widget _trainingPlansCard() {
    return InkWell(
      key: const ValueKey('open-training-plans'),
      onTap: _openTrainingPlans,
      borderRadius: BorderRadius.circular(19),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: _border),
        ),
        child: Row(
          children: [
            Container(
              width: 43,
              height: 43,
              decoration: BoxDecoration(
                color: const Color(0xFF123821),
                borderRadius: BorderRadius.circular(13),
              ),
              child:
                  const Icon(Icons.event_note_rounded, color: _green, size: 21),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.uiText('Training plans'),
                      style: _text(size: 15, weight: FontWeight.w700)),
                  Text(context.uiText('Follow a plan or create your own'),
                      style: _text(size: 11, color: _muted)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: _muted, size: 27),
          ],
        ),
      ),
    );
  }

  void _selectCoachSection(CoachSection section) {
    switch (section) {
      case CoachSection.coach:
        context.goNamed(CoachHomeWidget.routeName);
        return;
      case CoachSection.train:
        return;
      case CoachSection.events:
        context.goNamed(CoachEventsWidget.routeName);
        return;
    }
  }

  Future<void> _newRoutine() async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      settings: const RouteSettings(name: 'new-routine'),
      builder: (_) => const RoutineBuilderWidget(),
    ));
    if (saved == true && mounted) await _refreshLocal();
  }

  Future<void> _editRoutine(WorkoutRoutine routine) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      settings: const RouteSettings(name: 'edit-routine'),
      builder: (_) => RoutineBuilderWidget(routine: routine),
    ));
    if (saved == true && mounted) await _refreshLocal();
  }

  Future<void> _openRoutine(WorkoutRoutine routine,
      {bool startImmediately = false}) async {
    final completed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      settings: RouteSettings(
          name: startImmediately ? 'active-workout' : 'routine-detail'),
      builder: (_) => startImmediately
          ? ActiveWorkoutWidget(routine: routine)
          : RoutineDetailWidget(routine: routine),
    ));
    if (completed == true && mounted) await _refreshLocal();
  }

  Future<void> _refreshLocal() async {
    _routinesFuture = WorkoutRoutineStore.loadRoutines();
    _historyFuture = WorkoutRoutineStore.loadHistory();
    _scheduleFuture = WorkoutRoutineStore.loadSchedule();
    setState(() {});
    await Future.wait<dynamic>(
        [_routinesFuture, _historyFuture, _scheduleFuture]);
  }

  String _lastPerformedLabel(WorkoutRoutine routine) {
    final date = routine.lastPerformedAt;
    if (date == null) return context.uiText('New');
    final now = DateTime.now();
    final difference = DateTime(now.year, now.month, now.day)
        .difference(DateTime(date.year, date.month, date.day))
        .inDays;
    if (difference <= 0) return context.uiText('today');
    if (difference == 1) return context.uiText('yesterday');
    return context.uiText('{0} days ago', [difference]);
  }

  String _historyDate(DateTime date) {
    final now = DateTime.now();
    final difference = DateTime(now.year, now.month, now.day)
        .difference(DateTime(date.year, date.month, date.day))
        .inDays;
    if (difference == 0) return context.uiText('Today');
    if (difference == 1) return context.uiText('Yesterday');
    return MaterialLocalizations.of(context).formatMediumDate(date);
  }

  Widget _header(int streak) {
    final display = currentUserDisplayName.trim();
    final name =
        display.isEmpty ? context.uiText('athlete') : display.split(' ').first;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 17, 20, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  MaterialLocalizations.of(context)
                      .formatMediumDate(_selectedDate),
                  style: _text(size: 12, color: _muted),
                ),
                const SizedBox(height: 2),
                Text(context.uiText('Let\'s train, {0}', [name]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        _text(size: 25, weight: FontWeight.w700, height: 1.12)),
              ],
            ),
          ),
          WorkoutUnitSelector(
              onChanged: (unit) => setState(() => _weightUnit = unit)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            decoration: BoxDecoration(
              color: _card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: _border),
            ),
            child: Row(
              children: [
                const Icon(Icons.local_fire_department_rounded,
                    color: _flame, size: 19),
                const SizedBox(width: 6),
                Text('$streak',
                    style: _text(size: 14, weight: FontWeight.w700)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _sameDate(DateTime left, DateTime right) =>
      left.year == right.year &&
      left.month == right.month &&
      left.day == right.day;

  void _selectDate(DateTime date) {
    final normalized = DateTime(date.year, date.month, date.day);
    setState(() {
      _selectedDate = normalized;
      _visibleWeekStart =
          normalized.subtract(Duration(days: normalized.weekday - 1));
    });
  }

  void _moveWeek(int weeks) {
    setState(() {
      _visibleWeekStart = _visibleWeekStart.add(Duration(days: weeks * 7));
      _selectedDate = _visibleWeekStart;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.dark(
            primary: _green,
            onPrimary: _bg,
            surface: _card,
            onSurface: Colors.white,
          ),
          datePickerTheme: const DatePickerThemeData(
            backgroundColor: _card,
            dividerColor: _border,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) _selectDate(picked);
  }

  Widget _weekStrip() {
    final now = DateTime.now();
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 13, 4, 0),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                key: const ValueKey('calendar-previous-week'),
                tooltip: context.uiText('Previous week'),
                onPressed: () => _moveWeek(-1),
                icon:
                    const Icon(Icons.chevron_left_rounded, color: Colors.white),
              ),
              Expanded(
                child: TextButton.icon(
                  key: const ValueKey('calendar-date-picker'),
                  onPressed: _pickDate,
                  icon: const Icon(Icons.calendar_month_rounded,
                      color: _green, size: 18),
                  label: Text(
                    MaterialLocalizations.of(context)
                        .formatMonthYear(_selectedDate),
                    style: _text(size: 13, weight: FontWeight.w700),
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('calendar-next-week'),
                tooltip: context.uiText('Next week'),
                onPressed: () => _moveWeek(1),
                icon: const Icon(Icons.chevron_right_rounded,
                    color: Colors.white),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(7, (index) {
              final date = _visibleWeekStart.add(Duration(days: index));
              final today = _sameDate(date, now);
              final selected = _sameDate(date, _selectedDate);
              return Expanded(
                child: InkWell(
                  key: ValueKey(
                      'calendar-date-${WorkoutRoutineStore.dateKey(date)}'),
                  onTap: () => _selectDate(date),
                  borderRadius: BorderRadius.circular(24),
                  child: Column(
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(context.uiText(_weekdayShort[index]),
                            style: _text(
                                size: 10,
                                color: selected ? Colors.white : _muted,
                                weight: FontWeight.w600)),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: 35,
                        height: 35,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected ? _green : Colors.transparent,
                          shape: BoxShape.circle,
                          border: !selected && today
                              ? Border.all(color: _green)
                              : null,
                        ),
                        child: Text('${date.day}',
                            style: _text(
                                size: 13,
                                color: selected ? _bg : Colors.white,
                                weight: FontWeight.w700)),
                      ),
                      const SizedBox(height: 5),
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: today ? _green : Colors.transparent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Future<void> _openCompletedWorkout(WorkoutHistoryItem session) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      settings: const RouteSettings(name: 'completed-workout'),
      builder: (_) => WorkoutSummaryWidget(history: session),
    ));
  }

  Widget _todayCard(
    WorkoutRoutine routine, {
    WorkoutHistoryItem? completed,
    VoidCallback? onRemove,
  }) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(routine.name,
                        style: _text(size: 19, weight: FontWeight.w700)),
                    Text(
                        completed == null
                            ? context.uiText('{0} exercises · ~{1} min', [
                                routine.exercises.length,
                                routine.estimatedMinutes
                              ])
                            : context.uiText(
                                'Completed · {0} exercises · {1}', [
                                completed.exercisesDone,
                                workoutDurationLabel(completed.durationSeconds)
                              ]),
                        style: _text(size: 11, color: _muted)),
                  ],
                ),
              ),
              Column(
                children: [
                  Container(
                    width: 47,
                    height: 47,
                    decoration: BoxDecoration(
                      color: _green,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.fitness_center_rounded,
                        color: _bg, size: 21),
                  ),
                  if (onRemove != null)
                    IconButton(
                      key: ValueKey('remove-scheduled-${routine.id}'),
                      tooltip: context.uiText('Remove from this date'),
                      visualDensity: VisualDensity.compact,
                      onPressed: onRemove,
                      icon: const Icon(Icons.close_rounded,
                          color: _muted, size: 18),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: ValueKey(completed == null
                      ? 'preview-today-routine'
                      : 'view-today-routine'),
                  onPressed: () => _openRoutine(routine),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    side: const BorderSide(color: _border),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24)),
                  ),
                  child: Text(
                      completed == null
                          ? context.uiText('Preview')
                          : context.uiText('View routine'),
                      style: _text(size: 12, weight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  key: ValueKey(completed == null
                      ? 'start-today-workout'
                      : 'view-today-workout'),
                  onPressed: completed == null
                      ? () => _openRoutine(routine, startImmediately: true)
                      : () => _openCompletedWorkout(completed),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: _green,
                    foregroundColor: _bg,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24)),
                  ),
                  icon: Icon(
                      completed == null
                          ? Icons.play_arrow_rounded
                          : Icons.check_rounded,
                      size: 18),
                  label: Text(
                      completed == null
                          ? context.uiText('Start workout')
                          : context.uiText('View workout'),
                      style:
                          _text(size: 12, color: _bg, weight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String get _selectedDateLabel {
    final now = DateTime.now();
    if (_sameDate(_selectedDate, now)) return context.uiText("Today's plan");
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    if (_sameDate(_selectedDate, tomorrow))
      return context.uiText("Tomorrow's plan");
    if (_sameDate(_selectedDate, yesterday))
      return context.uiText("Yesterday's plan");
    return MaterialLocalizations.of(context).formatMediumDate(_selectedDate);
  }

  Future<void> _addScheduledWorkout(
    List<WorkoutRoutine> routines,
    List<String> scheduledIds,
  ) async {
    var query = '';
    var limit = 10;
    final selectedId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final filtered = routines
              .where((routine) => '${routine.name} ${routine.category}'
                  .toLowerCase()
                  .contains(query.trim().toLowerCase()))
              .toList();
          final visible = filtered.take(limit).toList();
          return Padding(
            padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
            child: SafeArea(
              top: false,
              child: Container(
                constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.76),
                decoration: const BoxDecoration(
                  color: _card,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(27)),
                  border: Border(top: BorderSide(color: _border)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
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
                            child: Text(context.uiText('Add workout'),
                                style:
                                    _text(size: 20, weight: FontWeight.w700)),
                          ),
                          IconButton(
                            tooltip: context.uiText('Close'),
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close_rounded,
                                color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: _routineSearch(
                        key: const ValueKey('schedule-routine-search'),
                        onChanged: (value) => setSheetState(() {
                          query = value;
                          limit = 10;
                        }),
                      ),
                    ),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        itemCount: visible.length +
                            (filtered.length > visible.length || visible.isEmpty
                                ? 1
                                : 0),
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, index) {
                          if (visible.isEmpty) {
                            return Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(
                                  context
                                      .uiText('No routines match your search.'),
                                  style: _text(color: _muted)),
                            );
                          }
                          if (index == visible.length) {
                            return TextButton(
                              key:
                                  const ValueKey('schedule-routines-show-more'),
                              onPressed: () => setSheetState(() => limit += 10),
                              child: Text(
                                  context.uiText('Show more ({0} remaining)',
                                      [filtered.length - visible.length]),
                                  style: _text(color: _green)),
                            );
                          }
                          final routine = visible[index];
                          final added = scheduledIds.contains(routine.id);
                          return Material(type: MaterialType.transparency, child: ListTile(
                            key: ValueKey('schedule-routine-${routine.id}'),
                            enabled: !added,
                            onTap: added
                                ? null
                                : () => Navigator.pop(sheetContext, routine.id),
                            tileColor: const Color(0xFF111111),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: const BorderSide(color: _border),
                            ),
                            leading: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: const Color(0xFF123821),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.fitness_center_rounded,
                                  color: _green, size: 18),
                            ),
                            title: Text(routine.name,
                                style:
                                    _text(size: 14, weight: FontWeight.w700)),
                            subtitle: Text(
                                context.uiText('{0} exercises',
                                    [routine.exercises.length]),
                                style: _text(size: 10, color: _muted)),
                            trailing: Text(
                                added
                                    ? context.uiText('Added')
                                    : context.uiText('Add'),
                                style: _text(
                                    size: 11,
                                    color: added ? _muted : _green,
                                    weight: FontWeight.w700)),
                          ));
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 18),
                      child: OutlinedButton.icon(
                        key: const ValueKey('schedule-create-routine'),
                        onPressed: () =>
                            Navigator.pop(sheetContext, '__create__'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          side: const BorderSide(color: _border),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: const Icon(Icons.add_rounded,
                            color: _green, size: 18),
                        label: Text(context.uiText('Create custom routine'),
                            style: _text(
                                size: 12,
                                color: _green,
                                weight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || selectedId == null) return;
    if (selectedId == '__create__') {
      final existingIds = routines.map((routine) => routine.id).toSet();
      await _newRoutine();
      final updatedRoutines = await WorkoutRoutineStore.loadRoutines();
      WorkoutRoutine? created;
      for (final routine in updatedRoutines) {
        if (!existingIds.contains(routine.id)) {
          created = routine;
          break;
        }
      }
      if (created != null) {
        await WorkoutRoutineStore.scheduleRoutine(_selectedDate, created.id);
        if (mounted) await _refreshLocal();
      }
      return;
    }
    await WorkoutRoutineStore.scheduleRoutine(_selectedDate, selectedId);
    if (mounted) await _refreshLocal();
  }

  Future<void> _removeScheduledWorkout(String routineId) async {
    await WorkoutRoutineStore.unscheduleRoutine(_selectedDate, routineId);
    if (mounted) await _refreshLocal();
  }

  Widget _emptySchedule(List<WorkoutRoutine> routines) => Container(
        padding: const EdgeInsets.fromLTRB(20, 25, 20, 20),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _border),
        ),
        child: Column(
          children: [
            const Icon(Icons.event_available_rounded, color: _muted, size: 36),
            const SizedBox(height: 10),
            Text(context.uiText('No workout scheduled'),
                style: _text(size: 14, weight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(context.uiText('Add any routine to this date.'),
                style: _text(size: 11, color: _muted)),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('add-scheduled-workout-empty'),
              onPressed: () => _addScheduledWorkout(routines, const []),
              style: FilledButton.styleFrom(
                backgroundColor: _green,
                foregroundColor: _bg,
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(context.uiText('Add workout'),
                  style: _text(size: 12, color: _bg, weight: FontWeight.w700)),
            ),
            if (WorkoutRoutineStore.dateKey(_selectedDate) ==
                WorkoutRoutineStore.dateKey(DateTime.now()))
              TextButton.icon(
                onPressed: () => context.pushNamed(CoachTrainerWidget.routeName,
                    queryParameters: {'suggestWorkout': 'true'}),
                icon: const Icon(Icons.auto_awesome_rounded,
                    color: _green, size: 16),
                label: Text(
                  Localizations.maybeLocaleOf(context)?.languageCode == 'sr'
                      ? 'Pitaj AI Coach za trening'
                      : 'Ask AI Coach for a workout',
                  style:
                      _text(size: 12, color: _green, weight: FontWeight.w600),
                ),
              ),
          ],
        ),
      );

  Widget _aiCoachCard() {
    return InkWell(
      onTap: () => context.goNamed(CoachHomeWidget.routeName),
      borderRadius: BorderRadius.circular(19),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        decoration: BoxDecoration(
          color: const Color(0xFF062814),
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: const Color(0xFF0C9A4D)),
        ),
        child: Row(
          children: [
            Container(
              width: 43,
              height: 43,
              decoration:
                  const BoxDecoration(color: _green, shape: BoxShape.circle),
              child:
                  const Icon(Icons.auto_awesome_rounded, color: _bg, size: 20),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.uiText('AI Coach'),
                      style: _text(size: 15, weight: FontWeight.w700)),
                  Text(context.uiText('Ask the expert or scan a machine'),
                      style: _text(size: 11, color: _muted)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: _green, size: 27),
          ],
        ),
      ),
    );
  }

  Widget _tabs() {
    const labels = ['Plans', 'Joined', 'History'];
    return Container(
      height: 52,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF181818),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: List.generate(labels.length, (index) {
          final selected = index == _tab;
          return Expanded(
            child: InkWell(
              key: ValueKey('training-tab-${labels[index].toLowerCase()}'),
              onTap: selected ? null : () => setState(() => _tab = index),
              borderRadius: BorderRadius.circular(22),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 170),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? _green : Colors.transparent,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Text(context.uiText(labels[index]),
                    style: _text(
                        size: 12,
                        color: selected ? _bg : _muted,
                        weight: FontWeight.w600)),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _routineCard(WorkoutRoutine routine) {
    return InkWell(
      key: ValueKey('routine-card-${routine.id}'),
      onTap: () => _openRoutine(routine),
      onLongPress: () => _editRoutine(routine),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        margin: const EdgeInsets.only(bottom: 11),
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _border),
        ),
        child: Row(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: const Color(0xFF111814),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _border),
              ),
              child: const Icon(Icons.fitness_center_rounded,
                  color: _green, size: 22),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(routine.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(size: 14, weight: FontWeight.w700)),
                  Text(routine.category,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(
                          size: 10, color: _green, weight: FontWeight.w600)),
                  Text(
                      context.uiText('{0} exercises · Last: {1}', [
                        routine.exercises.length,
                        _lastPerformedLabel(routine)
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(size: 10, color: _muted)),
                ],
              ),
            ),
            IconButton.filled(
              key: ValueKey('play-routine-${routine.id}'),
              tooltip: context.uiText('Start {0}', [routine.name]),
              onPressed: () => _openRoutine(routine, startImmediately: true),
              style: IconButton.styleFrom(
                backgroundColor: _green,
                foregroundColor: _bg,
                fixedSize: const Size(42, 42),
              ),
              icon: const Icon(Icons.play_arrow_rounded, size: 21),
            ),
            PopupMenuButton<String>(
              tooltip: context.uiText('Routine options'),
              color: const Color(0xFF202020),
              icon:
                  const Icon(Icons.more_vert_rounded, color: _muted, size: 20),
              onSelected: (value) async {
                if (value == 'edit') {
                  await _editRoutine(routine);
                } else if (value == 'delete') {
                  await WorkoutRoutineStore.deleteRoutine(routine.id);
                  if (mounted) await _refreshLocal();
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Text(context.uiText('Edit'), style: _text(size: 12)),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(context.uiText('Delete'),
                      style: _text(size: 12, color: const Color(0xFFFF7272))),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _newRoutineButton() {
    return OutlinedButton.icon(
      key: const ValueKey('new-routine'),
      onPressed: _newRoutine,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(55),
        side: const BorderSide(color: _border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      icon: const Icon(Icons.add_rounded, color: _green, size: 19),
      label: Text(context.uiText('New routine'),
          style: _text(size: 13, color: _green, weight: FontWeight.w700)),
    );
  }

  Widget _routineSearch(
      {required Key key,
      TextEditingController? controller,
      required ValueChanged<String> onChanged}) {
    return TextField(
      key: key,
      controller: controller,
      onChanged: onChanged,
      style: _text(size: 13),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: context.uiText('Search routines'),
        hintStyle: _text(size: 13, color: _muted),
        prefixIcon: const Icon(Icons.search_rounded, color: _muted),
        filled: true,
        fillColor: _card,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: _border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: _border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: _green),
        ),
      ),
    );
  }

  Widget _joinedCard(Training training) {
    final author = training.authorUsername.isNotEmpty
        ? '@${training.authorUsername}'
        : training.authorDisplayName;
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 25,
            backgroundColor: const Color(0xFF173A25),
            backgroundImage: training.authorPhotoUrl.isEmpty
                ? null
                : NetworkImage(training.authorPhotoUrl),
            child: training.authorPhotoUrl.isEmpty
                ? const Icon(Icons.groups_rounded, color: _green)
                : null,
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    training.title.isEmpty
                        ? context.uiText('Training event')
                        : training.title,
                    style: _text(size: 14, weight: FontWeight.w700)),
                Text(author.isEmpty ? context.uiText('GymFeed coach') : author,
                    style: _text(size: 11, color: _green)),
                Text(context.uiText('{0} joined', [training.participantCount]),
                    style: _text(size: 10, color: _muted)),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: () => showGymFeedEventDetails(
              context,
              training,
              initiallyJoined: true,
              onJoinedChanged: (_) => _refresh(),
              onDeleted: () {
                if (mounted) _refresh();
              },
            ),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: _border),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
            child: Text(context.uiText('Details'),
                style: _text(size: 11, weight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _progressCard() => InkWell(
        key: const ValueKey('open-exercise-progress'),
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'workout-progress'),
          builder: (_) => const WorkoutProgressWidget(),
        )),
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _border),
          ),
          child: Row(
            children: [
              const Icon(Icons.show_chart_rounded, color: _green, size: 23),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.uiText('Exercise progress'),
                        style: _text(size: 15, weight: FontWeight.w700)),
                    Text(context.uiText('Records and charts by exercise'),
                        style: _text(size: 11, color: _muted)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: _muted, size: 24),
            ],
          ),
        ),
      );

  Widget _historyCard(WorkoutHistoryItem item) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: InkWell(
        key: ValueKey('history-workout-${item.id}'),
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openCompletedWorkout(item),
        child: _historyCardContent(item),
      ),
    );
  }

  Widget _historyCardContent(WorkoutHistoryItem item) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(item.name,
                    style: _text(size: 15, weight: FontWeight.w700)),
              ),
              Text(_historyDate(item.startedAt),
                  style: _text(size: 10, color: _muted)),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right_rounded, color: _muted, size: 18),
            ],
          ),
          const SizedBox(height: 13),
          Row(
            children: [
              _historyMetric(
                  'Duration', workoutDurationLabel(item.durationSeconds)),
              _historyMetric('Volume',
                  '${_weightUnit.fromKg(item.totalVolume).round()} ${_weightUnit.name}'),
              _historyMetric('Sets', '${item.setsDone}'),
              if (item.timedSeconds > 0)
                _historyMetric(
                    'Timed', workoutDurationLabel(item.timedSeconds)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _historyMetric(String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.uiText(label), style: _text(size: 9, color: _muted)),
          const SizedBox(height: 2),
          Text(value, style: _text(size: 12, weight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _empty(String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 55),
      child: Column(
        children: [
          const Icon(Icons.fitness_center_rounded, color: _muted, size: 42),
          const SizedBox(height: 13),
          Text(context.uiText(message),
              textAlign: TextAlign.center,
              style: _text(size: 13, color: _muted)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final horizontal =
        media.size.width > 640 ? (media.size.width - 600) / 2 : 20.0;
    return MediaQuery(
      data: media.copyWith(
          textScaler: media.textScaler.clamp(maxScaleFactor: 1.35)),
      child: Scaffold(
        backgroundColor: _bg,
        bottomNavigationBar: wrapWithModel(
          model: _model.navBarModel,
          updateCallback: () => safeSetState(() {}),
          child: const NavBarWidget(selectPageIndex: 3),
        ),
        body: SafeArea(
          child: FutureBuilder<List<WorkoutRoutine>>(
            future: _routinesFuture,
            builder: (context, routineSnapshot) {
              final routines = routineSnapshot.data ?? const <WorkoutRoutine>[];
              // Days of followed plans live in the calendar and on the plan
              // page, not in the personal routine list.
              final ownRoutines = routines
                  .where((routine) => !isTrainingPlanRoutine(routine.id))
                  .toList();
              final matchingRoutines = ownRoutines
                  .where((routine) => '${routine.name} ${routine.category}'
                      .toLowerCase()
                      .contains(_routineQuery.trim().toLowerCase()))
                  .toList();
              final visibleRoutines =
                  matchingRoutines.take(_routineLimit).toList();
              return FutureBuilder<List<Training>>(
                future: _trainingsFuture,
                builder: (context, trainingSnapshot) {
                  final trainings = trainingSnapshot.data ?? const <Training>[];
                  final joined = trainings
                      .where((training) => training.joinedByMe)
                      .toList();
                  return FutureBuilder<List<WorkoutHistoryItem>>(
                    future: _historyFuture,
                    builder: (context, historySnapshot) {
                      final history =
                          historySnapshot.data ?? const <WorkoutHistoryItem>[];
                      return FutureBuilder<Map<String, List<String>>>(
                        future: _scheduleFuture,
                        builder: (context, scheduleSnapshot) {
                          final schedule = scheduleSnapshot.data ??
                              const <String, List<String>>{};
                          final scheduledIds = schedule[
                                  WorkoutRoutineStore.dateKey(_selectedDate)] ??
                              const <String>[];
                          final scheduledRoutines = routines
                              .where((routine) =>
                                  scheduledIds.contains(routine.id))
                              .toList();
                          final completedForDate =
                              <String, WorkoutHistoryItem>{};
                          for (final session in history) {
                            if (_sameDate(
                                session.startedAt.toLocal(), _selectedDate)) {
                              // History is newest first. Keep the latest
                              // session for this routine on the selected day.
                              completedForDate.putIfAbsent(
                                  session.routineId, () => session);
                            }
                          }
                          return RefreshIndicator(
                            onRefresh: _refresh,
                            color: _green,
                            backgroundColor: _card,
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              // The guided tour points at the plans card below.
                              cacheExtent: 2000,
                              padding: EdgeInsets.fromLTRB(
                                  horizontal, 16, horizontal, 28),
                              children: [
                                CoachSectionSwitcher(
                                  selected: CoachSection.train,
                                  onSelected: _selectCoachSection,
                                ),
                                _header(history.length),
                                TourAnchor(
                                  id: 'train-calendar',
                                  child: _weekStrip(),
                                ),
                                const SizedBox(height: 21),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(_selectedDateLabel,
                                          style: _text(
                                              size: 15,
                                              weight: FontWeight.w700)),
                                    ),
                                    if (scheduledRoutines.isNotEmpty)
                                      TextButton.icon(
                                        key: const ValueKey(
                                            'add-scheduled-workout'),
                                        onPressed: () => _addScheduledWorkout(
                                            ownRoutines, scheduledIds),
                                        icon: const Icon(Icons.add_rounded,
                                            color: _green, size: 17),
                                        label: Text(context.uiText('Add'),
                                            style: _text(
                                                size: 11,
                                                color: _green,
                                                weight: FontWeight.w700)),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                if (scheduledRoutines.isEmpty)
                                  _emptySchedule(ownRoutines)
                                else ...[
                                  ...scheduledRoutines.map((routine) => Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 10),
                                        child: _todayCard(
                                          routine,
                                          completed:
                                              completedForDate[routine.id],
                                          onRemove: () =>
                                              _removeScheduledWorkout(
                                                  routine.id),
                                        ),
                                      )),
                                ],
                                const SizedBox(height: 18),
                                _aiCoachCard(),
                                const SizedBox(height: 10),
                                TourAnchor(
                                  id: 'train-plans',
                                  child: _trainingPlansCard(),
                                ),
                                const SizedBox(height: 20),
                                _tabs(),
                                const SizedBox(height: 16),
                                if (_tab == 0) ...[
                                  _newRoutineButton(),
                                  const SizedBox(height: 12),
                                  _routineSearch(
                                    key: const ValueKey(
                                        'training-routine-search'),
                                    controller: _routineSearchController,
                                    onChanged: (value) => setState(() {
                                      _routineQuery = value;
                                      _routineLimit = 10;
                                    }),
                                  ),
                                  const SizedBox(height: 14),
                                  if (routineSnapshot.connectionState ==
                                      ConnectionState.waiting)
                                    const Padding(
                                      padding:
                                          EdgeInsets.symmetric(vertical: 45),
                                      child: Center(
                                          child: CircularProgressIndicator(
                                              color: _green, strokeWidth: 2.4)),
                                    )
                                  else if (ownRoutines.isEmpty)
                                    _empty(
                                        'No plans yet — create your first routine.'),
                                  if (ownRoutines.isNotEmpty &&
                                      matchingRoutines.isEmpty)
                                    _empty('No routines match your search.'),
                                  ...visibleRoutines.map(_routineCard),
                                  if (matchingRoutines.length >
                                      visibleRoutines.length)
                                    TextButton(
                                      key: const ValueKey(
                                          'training-routines-show-more'),
                                      onPressed: () =>
                                          setState(() => _routineLimit += 10),
                                      child: Text(
                                          context.uiText(
                                              'Show more ({0} remaining)', [
                                            matchingRoutines.length -
                                                visibleRoutines.length
                                          ]),
                                          style: _text(
                                              color: _green,
                                              weight: FontWeight.w600)),
                                    ),
                                ] else if (_tab == 1) ...[
                                  if (trainingSnapshot.connectionState ==
                                      ConnectionState.waiting)
                                    const Padding(
                                      padding:
                                          EdgeInsets.symmetric(vertical: 45),
                                      child: Center(
                                          child: CircularProgressIndicator(
                                              color: _green, strokeWidth: 2.4)),
                                    )
                                  else if (joined.isEmpty)
                                    _empty('Events you join will appear here.')
                                  else
                                    ...joined.map(_joinedCard),
                                ] else ...[
                                  if (historySnapshot.connectionState ==
                                      ConnectionState.waiting)
                                    const Padding(
                                      padding:
                                          EdgeInsets.symmetric(vertical: 45),
                                      child: Center(
                                          child: CircularProgressIndicator(
                                              color: _green, strokeWidth: 2.4)),
                                    )
                                  else if (history.isEmpty)
                                    _empty(
                                        'Completed workouts will appear here.')
                                  else ...[
                                    _progressCard(),
                                    const SizedBox(height: 12),
                                    ...history.map(_historyCard),
                                  ],
                                ],
                              ],
                            ),
                          );
                        },
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
