import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:momo/app.dart';

void main() {
  testWidgets('app shell boots with four tabs', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MomoApp()));
    await tester.pump();

    expect(find.text('复习'), findsWidgets);
    expect(find.text('选词'), findsWidgets);
    expect(find.text('统计'), findsWidgets);
    expect(find.text('我的'), findsWidgets);
  });
}
