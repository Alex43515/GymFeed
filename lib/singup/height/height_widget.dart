import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/custom_code/widgets/signup_ui.dart';
import '/index.dart';
import '/workout/routines/workout_units.dart';
import 'package:flutter/material.dart';
import 'height_model.dart';
export 'height_model.dart';

class HeightWidget extends StatefulWidget {
  const HeightWidget({super.key});

  static String routeName = 'Height';
  static String routePath = 'height';

  @override
  State<HeightWidget> createState() => _HeightWidgetState();
}

class _HeightWidgetState extends State<HeightWidget> {
  late HeightModel _model;

  final scaffoldKey = GlobalKey<ScaffoldState>();
  final _inches = TextEditingController();
  late bool _feet;
  static const _cmPerInch = 2.54;

  double? get _centimeters {
    final text = _model.textController.text.trim();
    if (!_feet) return double.tryParse(text.replaceAll(',', '.'));
    final feet = int.tryParse(text);
    final inchesText = _inches.text.trim().replaceAll(',', '.');
    final inches = inchesText.isEmpty ? 0.0 : double.tryParse(inchesText);
    if (feet == null ||
        feet < 0 ||
        feet > 9 ||
        inches == null ||
        !inches.isFinite ||
        inches < 0 ||
        inches >= 12) {
      return null;
    }
    return (feet * 12 + inches) * _cmPerInch;
  }

  void _showHeight(double centimeters) {
    if (_feet) {
      final tenthsOfInches = (centimeters / _cmPerInch * 10).round();
      _model.textController.text = '${tenthsOfInches ~/ 120}';
      _inches.text = formatWorkoutNumber((tenthsOfInches % 120) / 10);
    } else {
      _model.textController.text = formatWorkoutNumber(centimeters);
      _inches.clear();
    }
  }

  void _changeUnit(bool feet) {
    if (_feet == feet) return;
    final centimeters = _centimeters;
    setState(() {
      _feet = feet;
      if (centimeters != null &&
          centimeters.isFinite &&
          centimeters > 0 &&
          centimeters <= 300) {
        _showHeight(centimeters);
      } else {
        _model.textController!.clear();
        _inches.clear();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _model = createModel(context, () => HeightModel());

    _model.textController ??= TextEditingController();
    _model.textFieldFocusNode ??= FocusNode();
    final state = FFAppState();
    _feet = state.signupHeightInFeet ??
        (state.signupWeightUnit == WorkoutWeightUnit.lb);
    if (state.height > 0) _showHeight(state.height.toDouble());

    WidgetsBinding.instance.addPostFrameCallback((_) => safeSetState(() {}));
  }

  @override
  void dispose() {
    _inches.dispose();
    _model.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final filled = _model.textController.text.trim().isNotEmpty;

    return GestureDetector(
      onTap: () {
        FocusScope.of(context).unfocus();
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        key: scaffoldKey,
        backgroundColor: theme.secondary,
        body: SafeArea(
          top: true,
          child: Padding(
            padding:
                const EdgeInsetsDirectional.fromSTEB(28.0, 24.0, 28.0, 28.0),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      const SizedBox(height: 40.0),
                      Text(
                        context.uiText('What is\nYour Height?'),
                        textAlign: TextAlign.center,
                        style: theme.displaySmall.override(
                          fontFamily: 'Poppins',
                          color: theme.tertiary,
                          fontSize: 30.0,
                          letterSpacing: 0.0,
                          fontWeight: FontWeight.w700,
                          lineHeight: 1.15,
                        ),
                      ),
                      const SizedBox(height: 8.0),
                      Text(
                        context
                            .uiText('Complete your details to proceed further'),
                        textAlign: TextAlign.center,
                        style: theme.bodyMedium.override(
                          fontFamily: 'Poppins',
                          color: theme.secondaryText,
                          fontSize: 16.0,
                          letterSpacing: 0.0,
                        ),
                      ),
                      const SizedBox(height: 32.0),
                      Center(
                        child: signupUnitSelector(
                          context: context,
                          label: context.uiText('Height unit'),
                          units: const {false: 'cm', true: 'ft / in'},
                          selected: _feet,
                          onChanged: _changeUnit,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: signupTextField(
                              context: context,
                              controller: _model.textController!,
                              focusNode: _model.textFieldFocusNode,
                              hint: context
                                  .uiText(_feet ? 'Feet (ft)' : 'Height (cm)'),
                              keyboardType: TextInputType.numberWithOptions(
                                  decimal: !_feet),
                              onChanged: (_) => safeSetState(() {}),
                            ),
                          ),
                          if (_feet) ...[
                            const SizedBox(width: 12),
                            Expanded(
                              child: signupTextField(
                                context: context,
                                controller: _inches,
                                hint: context.uiText('Inches (in)'),
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                signupPageDots(context: context, active: 4),
                const SizedBox(height: 24.0),
                signupPrimaryButton(
                  context: context,
                  text: 'Next',
                  enabled: filled,
                  onPressed: () async {
                    final value = _centimeters;
                    if (value == null ||
                        !value.isFinite ||
                        value < 1 ||
                        value > 300) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            context.uiText(_feet
                                ? 'Enter a valid height. Inches must be less than 12.'
                                : 'Please enter a valid height in cm.'),
                            style: TextStyle(color: theme.secondary),
                          ),
                          backgroundColor: theme.primary,
                          duration: const Duration(milliseconds: 3000),
                        ),
                      );
                      return;
                    }
                    final state = FFAppState();
                    state.update(() {
                      state.height = value.round();
                      state.signupHeightInFeet = _feet;
                    });
                    context.pushNamed(WorkOutLevelWidget.routeName);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
