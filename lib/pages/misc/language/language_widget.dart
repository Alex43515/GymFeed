import 'package:flutter/material.dart';

import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';

class LanguageWidget extends StatelessWidget {
  const LanguageWidget({super.key});

  static String routeName = 'Language';
  static String routePath = 'language';

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final selected = Localizations.localeOf(context).languageCode;
    const options = {'en': 'English', 'sr': 'Srpski'};
    return Scaffold(
      backgroundColor: theme.primaryBackground,
      appBar: AppBar(
        backgroundColor: theme.primaryBackground,
        foregroundColor: theme.tertiary,
        elevation: 0,
        title: Text(context.uiText('Language'),
            style: const TextStyle(
                fontFamily: 'Poppins',
                fontSize: 18,
                fontWeight: FontWeight.w700)),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            for (final entry in options.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: const Color(0xFF171717),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                    side: BorderSide(
                        color: selected == entry.key
                            ? theme.primary
                            : const Color(0xFF303030)),
                  ),
                  child: Material(type: MaterialType.transparency, child: ListTile(
                    key: ValueKey('app-language-${entry.key}'),
                    selected: selected == entry.key,
                    onTap: () => setAppLanguage(context, entry.key),
                    title: Text(entry.value,
                        style: TextStyle(
                            fontFamily: 'Poppins',
                            color: theme.tertiary,
                            fontWeight: FontWeight.w600)),
                    trailing: selected == entry.key
                        ? Icon(Icons.check_circle_rounded, color: theme.primary)
                        : const Icon(Icons.circle_outlined,
                            color: Colors.white38),
                  )),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
