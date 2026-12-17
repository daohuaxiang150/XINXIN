import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/providers/app_providers.dart';
import 'core/theme/momo_theme.dart';
import 'shell/home_shell.dart';

class MomoApp extends ConsumerWidget {
  const MomoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(
      appSettingsProvider.select((s) => s.themeMode),
    );
    return MaterialApp(
      title: 'XINXIN',
      debugShowCheckedModeBanner: false,
      theme: MomoTheme.light(),
      darkTheme: MomoTheme.dark(),
      themeMode: themeMode.isLight ? ThemeMode.light : ThemeMode.dark,
      themeAnimationDuration: const Duration(milliseconds: 220),
      themeAnimationCurve: Curves.easeOutCubic,
      scrollBehavior: const MomoScrollBehavior(),
      home: const HomeShell(),
    );
  }
}
