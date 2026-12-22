import 'package:flutter/material.dart';

import '/backend/push_notifications/reminder_preferences.dart';

Future<void> showReminderSettings(BuildContext context) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFF151515),
      builder: (_) => const _ReminderSettingsSheet(),
    );

class _ReminderSettingsSheet extends StatefulWidget {
  const _ReminderSettingsSheet();

  @override
  State<_ReminderSettingsSheet> createState() => _ReminderSettingsSheetState();
}

class _ReminderSettingsSheetState extends State<_ReminderSettingsSheet> {
  late Future<ReminderPreferences> _preferences = ReminderService.load();
  bool _saving = false;

  String _text(String en, String sr) =>
      Localizations.maybeLocaleOf(context)?.languageCode == 'sr' ? sr : en;

  Future<void> _save(ReminderPreferences prefs) async {
    setState(() => _saving = true);
    try {
      await ReminderService.save(prefs);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_text(
          'Could not save. Check notification permission and your connection.',
          'Podešavanja nisu sačuvana. Proveri dozvolu za obaveštenja i internet.',
        )),
      ));
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: SafeArea(
          top: false,
          child: FutureBuilder<ReminderPreferences>(
            future: _preferences,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return TextButton(
                  onPressed: () =>
                      setState(() => _preferences = ReminderService.load()),
                  child: Text(_text('Could not load. Retry', 'Učitaj ponovo')),
                );
              }
              final prefs = snapshot.data;
              if (prefs == null) {
                return const SizedBox(
                    height: 120,
                    child: Center(child: CircularProgressIndicator()));
              }
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_text('GymFeed reminders', 'GymFeed podsetnici'),
                        style: const TextStyle(
                            color: Colors.white,
                            fontFamily: 'Poppins',
                            fontSize: 22,
                            fontWeight: FontWeight.w700)),
                    Text(
                      _text(
                        'Quiet hours 21:00–08:00. Train, Diary and Coach share a limit of one a day and three in seven days.',
                        'Tihi sati 21:00–08:00. Train, dnevnik i Coach zajedno šalju najviše jedan dnevno i tri u sedam dana.',
                      ),
                      style: const TextStyle(color: Colors.white70),
                    ),
                    const SizedBox(height: 12),
                    _toggle(prefs, ReminderKind.workout,
                        _text('Unfinished workout', 'Nezavršen trening')),
                    if (prefs.enabled.contains(ReminderKind.workout))
                      Material(type: MaterialType.transparency, child: ListTile(
                        title: Text(
                            _text('Workout reminder time', 'Vreme podsetnika'),
                            style: const TextStyle(color: Colors.white70)),
                        trailing: Text(
                          TimeOfDay(
                                  hour: prefs.workoutMinute ~/ 60,
                                  minute: prefs.workoutMinute % 60)
                              .format(context),
                          style: const TextStyle(color: Color(0xFF1FE276)),
                        ),
                        onTap: _saving ? null : () => _pickTime(prefs),
                      )),
                    _toggle(prefs, ReminderKind.meal,
                        _text('Empty Meal Diary', 'Prazan dnevnik ishrane')),
                    _toggle(
                        prefs,
                        ReminderKind.coach,
                        _text('AI Coach on my training days',
                            'AI Coach na dane treninga')),
                    if (prefs.enabled.contains(ReminderKind.coach))
                      Wrap(
                        spacing: 6,
                        children: [
                          for (var day = 1; day <= 7; day++)
                            FilterChip(
                              label: Text(_text(
                                const [
                                  'Mon',
                                  'Tue',
                                  'Wed',
                                  'Thu',
                                  'Fri',
                                  'Sat',
                                  'Sun'
                                ][day - 1],
                                const [
                                  'Pon',
                                  'Uto',
                                  'Sre',
                                  'Čet',
                                  'Pet',
                                  'Sub',
                                  'Ned'
                                ][day - 1],
                              )),
                              selected: prefs.days.contains(day),
                              onSelected: _saving
                                  ? null
                                  : (value) => setState(() {
                                        if (value) {
                                          prefs.days.add(day);
                                        } else {
                                          prefs.days.remove(day);
                                        }
                                      }),
                            ),
                        ],
                      ),
                    _toggle(
                        prefs,
                        ReminderKind.events,
                        _text('Events I joined',
                            'Događaji na koje sam prijavljen')),
                    _toggle(prefs, ReminderKind.starterPlan,
                        _text('Starter plan ready', 'Početni plan je spreman')),
                    const SizedBox(height: 12),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF1FE276),
                        foregroundColor: Colors.black,
                      ),
                      onPressed: _saving ||
                              (prefs.enabled.contains(ReminderKind.coach) &&
                                  prefs.days.isEmpty)
                          ? null
                          : () => _save(prefs),
                      child: Text(_saving
                          ? _text('Saving…', 'Čuvam…')
                          : _text('Save reminders', 'Sačuvaj podsetnike')),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );

  Widget _toggle(ReminderPreferences prefs, ReminderKind kind, String title) =>
      Material(type: MaterialType.transparency, child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        activeColor: const Color(0xFF1FE276),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        value: prefs.enabled.contains(kind),
        onChanged: _saving
            ? null
            : (enabled) => setState(() {
                  if (enabled) {
                    prefs.enabled.add(kind);
                  } else {
                    prefs.enabled.remove(kind);
                  }
                }),
      ));

  Future<void> _pickTime(ReminderPreferences prefs) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
          hour: prefs.workoutMinute ~/ 60, minute: prefs.workoutMinute % 60),
    );
    if (picked == null || !mounted) return;
    if (picked.hour < 8 || picked.hour >= 21) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_text('Choose a time from 08:00 to 20:59.',
            'Izaberi vreme od 08:00 do 20:59.')),
      ));
      return;
    }
    setState(() => prefs.workoutMinute = picked.hour * 60 + picked.minute);
  }
}
