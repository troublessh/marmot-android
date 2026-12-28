// Zbasa (marmot-android) — colour palettes, derived dark tokens, and typography helpers.
//
// Palette naming follows the Shinkansen services from upstream Yamabiko, with
// Nozomi (#007AFF) as the default Android accent. Derived dark-mode accents and
// semantic status colours follow yamabiko/gui/lib/theme.dart so light and dark
// surfaces maintain accessible contrast across all seven palettes.

import 'package:flutter/material.dart';

class YamabikoPalette {
  final String id;
  final String name;
  final String kana;
  final Color accent;
  final Color accentSoft;
  const YamabikoPalette(
    this.id,
    this.name,
    this.kana,
    this.accent,
    this.accentSoft,
  );
}

const List<YamabikoPalette> yamabikoPalettes = [
  YamabikoPalette(
    'nozomi',
    'Nozomi',
    'のぞみ',
    Color(0xFF007AFF),
    Color(0xFFE0EEFF),
  ),
  YamabikoPalette(
    'yamabiko',
    'Yamabiko',
    'やまびこ',
    Color(0xFF2E7D32),
    Color(0xFFDFF0DF),
  ),
  YamabikoPalette(
    'tsubasa',
    'Tsubasa',
    'つばさ',
    Color(0xFF7B4FBF),
    Color(0xFFE9E0F6),
  ),
  YamabikoPalette(
    'hayabusa',
    'Hayabusa',
    'はやぶさ',
    Color(0xFF00897B),
    Color(0xFFD5EFEA),
  ),
  YamabikoPalette(
    'komachi',
    'Komachi',
    'こまち',
    Color(0xFFB23A3A),
    Color(0xFFF7DEDE),
  ),
  YamabikoPalette(
    'kagayaki',
    'Kagayaki',
    'かがやき',
    Color(0xFF2F6FD0),
    Color(0xFFDCE7F9),
  ),
  YamabikoPalette('toki', 'Toki', 'とき', Color(0xFFD8698F), Color(0xFFF9E1EA)),
];

/// The palette and semantic status tokens in force.
class YamabikoColors {
  static YamabikoPalette _palette = yamabikoPalettes[0];

  static void usePalette(String id) {
    for (final p in yamabikoPalettes) {
      if (p.id == id) {
        _palette = p;
        return;
      }
    }
    _palette = yamabikoPalettes[0];
  }

  static YamabikoPalette get palette => _palette;

  /// Active brand accent colour (Nozomi iOS blue #007AFF by default).
  static Color get accent => _palette.accent;

  /// Light tint derived for the active palette (for light-mode containers).
  static Color get accentSoft => _palette.accentSoft;

  /// Theme-aware accent colour: lifts the active accent toward white in dark
  /// mode (matching yamabiko/gui/lib/theme.dart) for legible text and icons.
  static Color accentFor(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return dark
        ? Color.lerp(_palette.accent, Colors.white, 0.28)!
        : _palette.accent;
  }

  /// Theme-aware soft tint behind accent chips, highlights, and badges.
  static Color accentSoftFor(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (!dark) return _palette.accentSoft;
    return Color.alphaBlend(
      accentFor(context).withValues(alpha: 0.20),
      cardDark,
    );
  }

  static const Color field = Color(0xFFF2F2F7);
  static const Color fieldDark = Color(0xFF0F0F12);
  static const Color card = Colors.white;
  static const Color cardDark = Color(0xFF1C1C1E);
  static const Color orange = Color(0xFFD98200);
  static const Color orangeSoft = Color(0xFFFDEBD3);
  static const Color red = Color(0xFFE5381E);
  static const Color redSoft = Color(0xFFFAD4D4);

  /// Legacy muted icon colour (#8E8E93). Prefer [muted] for readable text.
  static const Color greyText = Color(0xFF8E8E93);

  /// Secondary text that clears 4.5:1 on both themes.
  static const Color mutedLight = Color(0xFF6C6C72);
  static const Color mutedDark = Color(0xFFB0B0B8);

  static Color muted(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? mutedDark : mutedLight;

  static const Color tile = Color(0xFFECECF0);
  static const Color tileDark = Color(0xFF2C2C2E);

  /// Semantic status colours aligned with upstream yamabiko:
  /// running (normal / fast), late (warning / degraded), stopped (error).
  static Color running(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF4CC764)
          : const Color(0xFF008803);

  static Color runningSoft(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF162C1B)
          : const Color(0xFFE5F4E6);

  static Color late(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFFF2B13A)
          : const Color(0xFFB26A00);

  static Color lateSoft(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF2E2414)
          : const Color(0xFFFDF2DE);

  static Color stopped(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFFFF6B57)
          : const Color(0xFFC82814);

  static Color stoppedSoft(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF331B18)
          : const Color(0xFFFCE8E5);
}

/// Locale-aware CJK font fallback so Chinese and Japanese glyphs stay unified.
List<String> fontFallbackFor(Locale locale) {
  if (locale.languageCode == 'ja') {
    return const [
      'Noto Sans JP',
      'Noto Sans CJK JP',
      'Hiragino Sans',
      'Roboto',
    ];
  }
  return const [
    'Noto Sans SC',
    'Noto Sans CJK SC',
    'PingFang SC',
    'Roboto',
  ];
}

/// The app's own release, shown at the foot of the settings page.
const String kAppVersion = '2.10.5';
