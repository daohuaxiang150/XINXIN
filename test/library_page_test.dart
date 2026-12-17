import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:momo/core/theme/momo_theme.dart';
import 'package:momo/features/library/library_page.dart';

void main() {
  testWidgets('library page lays out sections', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MomoTheme.dark(),
          home: const Scaffold(body: LibraryPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('词库'), findsOneWidget);
    expect(find.text('每日学习量'), findsOneWidget);
    expect(find.text('新词待选'), findsOneWidget);
  });
}
