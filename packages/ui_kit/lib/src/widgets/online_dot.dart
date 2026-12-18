import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// 在线状态点：颜色 + 光晕双重编码，不单纯依赖颜色区分。
class OnlineDot extends StatelessWidget {
  const OnlineDot({super.key, required this.active, this.size = 8});

  final bool active;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = active ? AppTokens.online : scheme.outlineVariant;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: active
            ? <BoxShadow>[
                BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 6, spreadRadius: 2),
              ]
            : const <BoxShadow>[],
      ),
    );
  }
}
