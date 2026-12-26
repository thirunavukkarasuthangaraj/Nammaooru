import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nammaooru_mobile_app/core/localization/language_provider.dart';
import 'package:nammaooru_mobile_app/dev/food_order_preview.dart';
import 'package:nammaooru_mobile_app/features/customer/screens/food_order_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Runs against the preview menu, so no test touches the network.
void main() {
  Future<void> open(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => LanguageProvider(),
        child: MaterialApp(
          home: FoodOrderScreen(
            shopId: 1,
            shopName: 'Vadamalai',
            service: PreviewFoodOrderService(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // Scrolls the text to the middle of the list first, clear of the pinned
  // header and the bottom bar, then taps it.
  Future<void> tapInView(WidgetTester tester, String text) async {
    // The list builds lazily, so drag until the text exists at all.
    for (var i = 0; i < 40 && find.text(text).evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -250));
      await tester.pumpAndSettle();
    }
    // A dish name can also sit in a meal plan's list above; the tile is last.
    final finder = find.text(text).last;
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('a pack adds its price and people, twice doubles both',
      (tester) async {
    await open(tester);

    expect(find.text('Sambar Sadam'), findsOneWidget);
    expect(find.text('No packs added yet'), findsOneWidget);

    await tester.tap(find.text('ADD').first);
    await tester.pumpAndSettle();
    expect(find.text('10 people · 1 dish'), findsOneWidget);
    expect(find.text('₹1,000'), findsWidgets);

    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('20 people · 1 dish'), findsOneWidget);
    expect(find.text('₹2,000'), findsOneWidget);
    // The live strip shows what is in the combo.
    expect(find.text('Includes'), findsOneWidget);
    expect(find.text('Sambar Sadam ×2'), findsOneWidget);
  });

  testWidgets('function price follows the head count and its discount tier',
      (tester) async {
    await open(tester);

    await tester.tap(find.text('Function'));
    await tester.pumpAndSettle();

    // Starts on the popular plan at the minimum head count: 140 x 50.
    expect(find.text('50 guests · ₹140 each'), findsOneWidget);
    expect(find.text('₹7,000'), findsOneWidget);

    // 100 guests reaches the 5% tier: 133 x 100.
    await tapInView(tester, '100+');
    await tester.pumpAndSettle();
    expect(find.text('100 guests · ₹133 each'), findsOneWidget);
    expect(find.text('₹13,300'), findsOneWidget);
    expect(find.text('You get 5% off for 100 guests'), findsOneWidget);
  });

  testWidgets('a build-your-own menu adds up the dishes picked',
      (tester) async {
    await open(tester);

    await tester.tap(find.text('Function'));
    await tester.pumpAndSettle();

    await tapInView(tester, 'Make your own menu');
    expect(find.text('50 guests · choose dishes'), findsOneWidget);

    for (final dish in ['Mushroom Rice', 'Curd', 'Pickle']) {
      await tapInView(tester, dish);
    }

    // 45 + 10 + 3 = 58 per guest, 50 guests.
    expect(find.text('50 guests · ₹58 each'), findsOneWidget);
    expect(find.text('₹2,900'), findsOneWidget);
  });
}
