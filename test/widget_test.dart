import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero9pos/app/theme.dart';
import 'package:zero9pos/shared/ui/category_visuals.dart';
import 'package:zero9pos/shared/ui/widgets.dart';

void main() {
  testWidgets('brand mark renders inside the light theme', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: Center(child: BrandMark(size: 48)),
        ),
      ),
    );

    expect(find.byType(BrandMark), findsOneWidget);
    expect(find.text('0x9'), findsOneWidget);
  });

  testWidgets('surface card renders its child and handles taps',
      (tester) async {
    var taps = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Center(
            child: SurfaceCard(
              onTap: () => taps++,
              child: const Text('Configuration'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Configuration'), findsOneWidget);

    await tester.tap(find.byType(SurfaceCard));
    await tester.pumpAndSettle();

    expect(taps, 1);
  });
}
