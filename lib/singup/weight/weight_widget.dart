import '/flutter_flow/app_localization.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/custom_code/widgets/signup_ui.dart';
import '/index.dart';
import '/workout/routines/workout_units.dart';
import 'package:flutter/material.dart';
import 'weight_model.dart';
export 'weight_model.dart';

class WeightWidget extends StatefulWidget {
  const WeightWidget({super.key});

  static String routeName = 'Weight';
  static String routePath = 'weight';

  @override
  State<WeightWidget> createState() => _WeightWidgetState();
}

class _WeightWidgetState extends State<WeightWidget> {
  late WeightModel _model;

  final scaffoldKey = GlobalKey<ScaffoldState>();
  late WorkoutWeightUnit _unit;

  double? get _input => double.tryParse(
        _model.textController.text.trim().replaceAll(',', '.'),
      );

  void _changeUnit(WorkoutWeightUnit unit) {
    if (unit == _unit) return;
    final value = _input;
    setState(() {
      if (value != null && value.isFinite && value > 0) {
        _model.textController.text = unit.format(_unit.toKg(value));
      }
      _unit = unit;
    });
  }

  @override
  void initState() {
    super.initState();
    _model = createModel(context, () => WeightModel());
    final state = FFAppState();
    _unit = state.signupWeightUnit;
    _model.textController ??= TextEditingController(
      text: state.weight > 0 ? _unit.format(state.weight.toDouble()) : '',
    );
    _model.textFieldFocusNode ??= FocusNode();

    WidgetsBinding.instance.addPostFrameCallback((_) => safeSetState(() {}));
  }

  @override
  void dispose() {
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
                        context.uiText('What is\nYour Weight?'),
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
                          label: context.uiText('Weight unit'),
                          units: const {
                            WorkoutWeightUnit.kg: 'kg',
                            WorkoutWeightUnit.lb: 'lb',
                          },
                          selected: _unit,
                          onChanged: _changeUnit,
                        ),
                      ),
                      const SizedBox(height: 12),
                      signupTextField(
                        context: context,
                        controller: _model.textController!,
                        focusNode: _model.textFieldFocusNode,
                        hint: context.uiText('Weight ({0})', [_unit.name]),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        onChanged: (_) => safeSetState(() {}),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                signupPageDots(context: context, active: 3),
                const SizedBox(height: 24.0),
                signupPrimaryButton(
                  context: context,
                  text: 'Next',
                  enabled: filled,
                  onPressed: () async {
                    final input = _input;
                    final kilograms = input == null ? null : _unit.toKg(input);
                    if (kilograms == null ||
                        !kilograms.isFinite ||
                        kilograms < 1 ||
                        kilograms > 500) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            context.uiText(
                                'Please enter a valid weight in {0}.',
                                [_unit.name]),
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
                      state.weight = kilograms.round();
                      state.signupWeightUnit = _unit;
                    });
                    context.pushNamed(HeightWidget.routeName);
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
