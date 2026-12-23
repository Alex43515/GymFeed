import 'package:cupertino_ui/cupertino_ui.dart' as cupertino;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as material;

/// Texts for the editing package's own Material and Cupertino widgets.
///
/// The whole app needs them, not only [EditorSurroundings]: Flutter draws the
/// Copy and Paste menu above every page, outside of the editor.
const editorTexts = <LocalizationsDelegate<dynamic>>[
  _Texts<material.MaterialLocalizations>(
    material.DefaultMaterialLocalizations(),
  ),
  _Texts<cupertino.CupertinoLocalizations>(
    cupertino.DefaultCupertinoLocalizations(),
  ),
];

/// The editing package uses its own copy of the Material and Cupertino
/// widgets, which do not see the ones our app is built on. This gives them
/// the texts and the surface they look for.
class EditorSurroundings extends StatelessWidget {
  const EditorSurroundings({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Localizations.override(
    context: context,
    delegates: editorTexts,
    child: material.Material(
      type: material.MaterialType.transparency,
      child: child,
    ),
  );
}

class _Texts<T> extends LocalizationsDelegate<T> {
  const _Texts(this.texts);

  final T texts;

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<T> load(Locale locale) => SynchronousFuture<T>(texts);

  @override
  bool shouldReload(_Texts<T> old) => false;
}
