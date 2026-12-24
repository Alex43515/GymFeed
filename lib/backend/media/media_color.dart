import 'dart:math';

/// Colour changes for photos and videos. Every change is one 4x5 colour
/// matrix, because the phone's video tool and the screen can both draw those,
/// so the finished file looks like what was shown.
typedef ColorMatrix = List<double>;

const ColorMatrix sameColors = [
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0, //
  0, 0, 1, 0, 0, //
  0, 0, 0, 1, 0, //
];

/// [first] and then [second].
ColorMatrix joinColors(ColorMatrix first, ColorMatrix second) => [
  for (var row = 0; row < 4; row++)
    for (var column = 0; column < 5; column++)
      [
        for (var i = 0; i < 4; i++) second[row * 5 + i] * first[i * 5 + column],
        if (column == 4) second[row * 5 + 4],
      ].fold(0.0, (sum, value) => sum + value),
];

/// [colors] at a part of their strength, from 0 to 1.
ColorMatrix fadeColors(ColorMatrix colors, double strength) => [
  for (var i = 0; i < 20; i++)
    sameColors[i] + (colors[i] - sameColors[i]) * strength,
];

ColorMatrix _scale(double r, double g, double b, [double add = 0]) => [
  r, 0, 0, 0, add, //
  0, g, 0, 0, add, //
  0, 0, b, 0, add, //
  0, 0, 0, 1, 0, //
];

ColorMatrix _brightness(double value) => _scale(1, 1, 1, value * 255);

/// Middle grey stays as it is.
ColorMatrix _contrast(double value) =>
    _scale(1 + value, 1 + value, 1 + value, -127.5 * value);

/// -1 is black and white.
ColorMatrix _saturation(double value) {
  const r = 0.2126, g = 0.7152, b = 0.0722;
  final s = 1 + value;
  final rest = 1 - s;
  return [
    rest * r + s, rest * g, rest * b, 0, 0, //
    rest * r, rest * g + s, rest * b, 0, 0, //
    rest * r, rest * g, rest * b + s, 0, 0, //
    0, 0, 0, 1, 0, //
  ];
}

ColorMatrix _warmth(double value) =>
    _scale(1 + value, 1 + value * 0.2, 1 - value);

/// Towards pink, or towards green below zero.
ColorMatrix _tint(double value) =>
    _scale(1 + value * 0.5, 1 - value, 1 + value * 0.5);

/// Moves the dark parts; white stays white.
ColorMatrix _shadows(double value) =>
    _scale(1 - value, 1 - value, 1 - value, 255 * value);

/// Moves the bright parts; black stays black.
ColorMatrix _highlights(double value) =>
    _scale(1 + value, 1 + value, 1 + value);

/// Like an old print: softer and with no real black.
ColorMatrix _fade(double value) =>
    _scale(1 - value, 1 - value, 1 - value, 110 * value);

ColorMatrix _all(List<ColorMatrix> steps) => steps.reduce(joinColors);

/// GymFeed's own filters.
enum MediaFilter {
  original('Original'),
  clean('Clean'),
  vivid('Vivid'),
  power('Power'),
  warm('Warm'),
  sunrise('Sunrise'),
  cold('Cold'),
  steel('Steel'),
  night('Night'),
  film('Film'),
  mono('Black and white'),
  iron('Iron');

  const MediaFilter(this.label);

  final String label;

  static MediaFilter named(String? name) =>
      values.firstWhere((value) => value.name == name, orElse: () => original);

  ColorMatrix get colors => switch (this) {
    original => sameColors,
    clean => _all([_shadows(0.05), _highlights(0.07), _saturation(0.05)]),
    vivid => _all([_saturation(0.35), _contrast(0.08)]),
    power => _all([_contrast(0.24), _saturation(0.1), _brightness(-0.02)]),
    warm => _all([_warmth(0.06), _saturation(0.1)]),
    sunrise => _all([_warmth(0.1), _tint(0.05), _fade(0.12)]),
    cold => _all([_warmth(-0.1), _highlights(0.04)]),
    steel => _all([_saturation(-0.45), _warmth(-0.07), _contrast(0.16)]),
    night => _all([_brightness(-0.07), _warmth(-0.08), _contrast(0.16)]),
    film => _all([_saturation(-0.2), _warmth(0.06), _fade(0.22)]),
    mono => _saturation(-1),
    iron => _all([_saturation(-1), _contrast(0.35), _brightness(-0.03)]),
  };
}

/// Changes the person sets with a slider, from -1 to 1.
enum MediaAdjustment {
  brightness('Brightness'),
  contrast('Contrast'),
  saturation('Saturation'),
  warmth('Warmth'),
  tint('Tint'),
  highlights('Bright parts'),
  shadows('Dark parts'),
  fade('Fade colors', lowest: 0),

  // These need the pixels around, so they are drawn into the photo itself.
  sharpness('Sharpness', lowest: 0, colorsOnly: false),
  vignette('Dark edges', lowest: 0, colorsOnly: false);

  const MediaAdjustment(this.label, {this.lowest = -1, this.colorsOnly = true});

  final String label;
  final double lowest;

  /// A video can only change its colors.
  final bool colorsOnly;

  ColorMatrix colors(double value) {
    final v = value.clamp(lowest, 1.0);
    return switch (this) {
      brightness => _brightness(v * 0.25),
      contrast => _contrast(v * 0.5),
      // Down to black and white.
      saturation => _saturation(v < 0 ? v : v * 0.8),
      warmth => _warmth(v * 0.25),
      tint => _tint(v * 0.2),
      highlights => _highlights(v * 0.35),
      shadows => _shadows(v * 0.3),
      fade => _fade(v * 0.5),
      sharpness || vignette => sameColors,
    };
  }
}

/// All of [steps] as one matrix, or null when they change nothing.
ColorMatrix? combinedColors(Iterable<ColorMatrix> steps) {
  final all = steps.fold(sameColors, joinColors);
  var most = 0.0;
  for (var i = 0; i < 20; i++) {
    final part = i % 5 == 4 ? 255 : 1;
    most = max(most, (all[i] - sameColors[i]).abs() / part);
  }
  return most < 0.002 ? null : all;
}
