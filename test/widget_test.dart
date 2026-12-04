// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ecocycle_app/core/api_service.dart';
import 'package:ecocycle_app/screens/eco_bot_assistant_screen.dart';
import 'package:ecocycle_app/screens/eco_points_wallet_screen.dart';

void main() {
  testWidgets('Material app smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('EcoCycle'))),
    );

    expect(find.text('EcoCycle'), findsOneWidget);
  });

  test('demo login persists a local demo user without an auth token', () async {
    SharedPreferences.setMockInitialValues({'token': 'previous-token'});

    await ApiService.loginDemo();

    final preferences = await SharedPreferences.getInstance();
    final user = await ApiService.getStoredUser();
    expect(preferences.getString('token'), isNull);
    expect(user?['isDemo'], isTrue);
    expect(user?['email'], 'demo@ecocycle.local');
    expect(user?['points'], 250);
  });

  testWidgets(
    'wallet shows account details and an empty backend-ready history',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'user':
            '{"firstName":"Demo","lastName":"User","points":250,"isDemo":true}',
      });

      await tester.pumpWidget(
        MaterialApp(
          home: EcoPointsWalletScreen(
            onBack: () {},
            onNewPickup: () {},
            onRedeemRewards: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText() == 'My Eco Points Wallet: Demo User',
        ),
        findsOneWidget,
      );
      expect(find.text('Available EcoPoints'), findsOneWidget);
      expect(find.text('250'), findsOneWidget);
      expect(find.text('Pending Pickup Points'), findsOneWidget);
      expect(find.text('Completed Pickups'), findsOneWidget);
      expect(find.text('My Recycling Orders & Points History'), findsOneWidget);
      expect(find.text('Order Code'), findsOneWidget);
      expect(find.text('Recycled Materials'), findsOneWidget);
      expect(find.text('Address'), findsOneWidget);
      expect(find.text('Status'), findsOneWidget);
      expect(find.text('Points'), findsOneWidget);
      expect(find.text('No recycling orders yet.'), findsOneWidget);
    },
  );

  testWidgets('EcoBot shows prompts and answers balance questions', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'user': '{"firstName":"Demo","lastName":"User","points":250}',
    });

    await tester.pumpWidget(
      MaterialApp(home: EcoBotAssistantScreen(onClose: () {})),
    );
    await tester.pumpAndSettle();

    expect(find.text('EcoBot Assistant'), findsOneWidget);
    expect(find.text('What is my points balance?'), findsOneWidget);
    await tester.tap(find.text('What is my points balance?'));
    await tester.pumpAndSettle();
    expect(find.text('Your EcoPoints balance is 250.'), findsOneWidget);
  });
}
