import 'package:material_ui/material_ui.dart';

/// 设计令牌。三端共用一套间距、圆角与字号，桌面与移动只在布局层分叉。
class AppTokens {
  const AppTokens._();

  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space20 = 20;
  static const double space24 = 24;

  static const double radiusSmall = 8;
  static const double radiusCard = 16;
  static const double radiusPill = 999;

  static const Color brandSeed = Color(0xFF12B76A);
  static const Color online = Color(0xFF22C55E);

  static const Color lightSurface = Color(0xFFF7F7F8);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color darkSurface = Color(0xFF0F0F11);
  static const Color darkCard = Color(0xFF1B1B1F);
}

class AppTheme {
  const AppTheme._();

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final scheme = ColorScheme.fromSeed(
      seedColor: AppTokens.brandSeed,
      brightness: brightness,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme);

    return base.copyWith(
      scaffoldBackgroundColor: isLight ? AppTokens.lightSurface : AppTokens.darkSurface,
      textTheme: base.textTheme
          .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface),
      snackBarTheme: base.snackBarTheme.copyWith(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusSmall),
        ),
      ),
    );
  }
}
