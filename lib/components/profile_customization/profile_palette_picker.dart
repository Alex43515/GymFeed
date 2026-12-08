import '/flutter_flow/app_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '/backend/supabase/repositories/profile_customization_repository.dart';
import 'profile_header_backdrop.dart';

class ProfilePalettePicker extends StatelessWidget {
  const ProfilePalettePicker({
    super.key,
    required this.label,
    required this.colors,
    required this.selected,
    required this.onChanged,
  });

  final String label;
  final List<String> colors;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.uiText(label),
            style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 10),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final hex in colors)
              Semantics(
                selected: selected == hex,
                child: Tooltip(
                  message: hex,
                  child: InkWell(
                    key: ValueKey('$label-$hex'),
                    customBorder: const CircleBorder(),
                    onTap: () => onChanged(hex),
                    child: Container(
                      width: 46,
                      height: 46,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color:
                              selected == hex ? scheme.primary : scheme.outline,
                          width: selected == hex ? 2 : 1,
                        ),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: profileColor(hex),
                        ),
                        child: selected == hex
                            ? Icon(Icons.check_rounded,
                                color: profileInk(profileColor(hex)), size: 19)
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        TextButton.icon(
          onPressed: () async {
            final value = await showModalBottomSheet<String>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              showDragHandle: true,
              builder: (_) =>
                  _CustomColorSheet(initial: selected, title: label),
            );
            if (value != null && context.mounted) onChanged(value);
          },
          icon: Icon(selected.isEmpty || colors.contains(selected)
              ? Icons.colorize_rounded
              : Icons.check_circle_outline_rounded),
          label: Text(colors.contains(selected) || selected.isEmpty
              ? context.uiText('Custom color')
              : context.uiText('Custom color · {0}', [selected])),
        ),
      ],
    );
  }
}

class _CustomColorSheet extends StatefulWidget {
  const _CustomColorSheet({required this.initial, required this.title});

  final String initial, title;

  @override
  State<_CustomColorSheet> createState() => _CustomColorSheetState();
}

class _CustomColorSheetState extends State<_CustomColorSheet> {
  late HSVColor _hsv = HSVColor.fromColor(profileColor(
    widget.initial.isEmpty ? '#0FE26D' : widget.initial,
  ));
  late final TextEditingController _hex =
      TextEditingController(text: _format(_hsv));

  String _format(HSVColor hsv) {
    final color = hsv.toColor();
    final rgb = [color.r, color.g, color.b]
        .map((channel) =>
            (channel * 255).round().toRadixString(16).padLeft(2, '0'))
        .join();
    return '#${rgb.toUpperCase()}';
  }

  void _change(HSVColor hsv) => setState(() {
        _hsv = hsv;
        _hex.text = _format(hsv);
      });

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            22, 0, 22, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.uiText(widget.title),
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            Container(
              height: 68,
              decoration: BoxDecoration(
                  color: _hsv.toColor(),
                  borderRadius: BorderRadius.circular(14)),
              alignment: Alignment.center,
              child: Text(_format(_hsv),
                  style: TextStyle(
                      color: profileInk(_hsv.toColor()),
                      fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 12),
            Text(context.uiText('Hue')),
            Slider(
                value: _hsv.hue,
                max: 360,
                activeColor: HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor(),
                onChanged: (v) => _change(_hsv.withHue(v))),
            Text(context.uiText('Saturation')),
            Slider(
                value: _hsv.saturation,
                onChanged: (v) => _change(_hsv.withSaturation(v))),
            Text(context.uiText('Brightness')),
            Slider(
                value: _hsv.value,
                onChanged: (v) => _change(_hsv.withValue(v))),
            TextField(
              controller: _hex,
              maxLength: 7,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[#0-9A-Fa-f]'))
              ],
              decoration: InputDecoration(
                  labelText: context.uiText('Hex color'), hintText: '#0FE26D'),
              onChanged: (value) => setState(() {
                if (ProfileCustomization.isColor(value)) {
                  _hsv = HSVColor.fromColor(profileColor(value));
                }
              }),
            ),
            FilledButton(
              onPressed: ProfileCustomization.isColor(_hex.text)
                  ? () => Navigator.pop(context, _hex.text.toUpperCase())
                  : null,
              child: Text(context.uiText('Use color')),
            ),
          ],
        ),
      ),
    );
  }
}
