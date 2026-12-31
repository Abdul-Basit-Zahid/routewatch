// Wallet money and Premium are paid for through Polar, in its sandbox. A pretend page stands in for Polar's.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/polar.dart';
import 'package:routewatch/wallet.dart';
import '../helpers.dart';

void main() {
  test('only takes sandbox links', () {
    expect(FakePolar().polar.sellsPremium, isTrue);
    expect(const Polar(premium: 'https://buy.polar.sh/abc').sellsPremium, isFalse);
    expect(const Polar(wallet: 'https://sandbox.polar.sh.evil.com/').takesMoney, isFalse);
    expect(const Polar().takesMoney, isFalse);
  });

  test('the page knows the amount, and the email except for the made-up demo ones', () {
    final polar = FakePolar().polar;
    expect(polar.checkout('a@b.com', rupees: 500).queryParameters, containsPair('amount', '50000'));
    expect(polar.checkout('a@b.com').queryParameters, containsPair('customer_email', 'a@b.com'));
    expect(polar.checkout('rider@routewatch.demo').queryParameters, isNot(contains('customer_email')));
  });

  test('Autopilot is free until payments are set up, then needs Premium', () async {
    expect(AppModel(llm: FakeLlm(), accounts: signedIn()).canAutopilot, isTrue);

    final app = AppModel(llm: FakeLlm(), accounts: signedIn(), polar: FakePolar().polar);
    expect(app.canAutopilot, isFalse);
    await app.accounts.update((u) => u.premium = true);
    expect(app.canAutopilot, isTrue);

    app.trip.autopilot = true;
    await app.accounts.update((u) => u.premium = false);
    expect(app.trip.autopilot, isFalse);
  });

  late AppModel app;
  late void Function(String) goTo;

  /// Opens the profile of an app that pays through [polar].
  Future<void> openProfile(WidgetTester tester, FakePolar polar) async {
    app = AppModel(
      llm: FakeLlm(),
      mapTiles: false,
      accounts: signedIn(),
      polar: polar.polar,
      checkout: (page, onAddress) {
        goTo = onAddress;
        return Text('pretend checkout ${page.path}');
      },
    );
    await showApp(tester, app);
    await tapOn(tester, find.byTooltip('Profile'));
  }

  /// Polar opens the checkout, and the app has time to ask about it.
  Future<void> checkoutOpens(WidgetTester tester) async {
    goTo('https://sandbox.polar.sh/checkout/polar_c_abc123456789');
    await tester.pump(const Duration(seconds: 3));
  }

  testWidgets('subscribing from Profile turns Premium on once it is paid', (tester) async {
    final polar = FakePolar();
    await openProfile(tester, polar);
    await tapOn(tester, find.text('Subscribe'));
    expect(find.text('pretend checkout /premium'), findsOneWidget);
    await checkoutOpens(tester);
    expect(app.accounts.current!.premium, isFalse);
    polar.status = 'succeeded';
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(app.accounts.current!.premium, isTrue);
    expect(find.text('On. Autopilot can switch buses for you.'), findsOneWidget);
  });

  testWidgets('money is added through the checkout, and every payment is listed', (tester) async {
    final polar = FakePolar();
    await openProfile(tester, polar);
    Future<void> pay() async {
      await tapOn(tester, find.text('Add money'));
      await tapOn(tester, find.text('Pay'));
      expect(find.text('pretend checkout /wallet'), findsOneWidget);
    }

    await pay();
    await checkoutOpens(tester);
    polar.status = 'succeeded';
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(app.bookings.balance('test@routewatch.demo'), 500);

    polar.status = 'open';
    await pay();
    goTo('https://sandbox.polar.sh/checkout/polar_c_xyz987654321');
    await tester.pump(const Duration(seconds: 3));
    await tester.pageBack(); // changed their mind
    await tester.pumpAndSettle();
    expect(app.bookings.balance('test@routewatch.demo'), 500);
    expect(app.bookings.wallet.all.last.status, PaymentStatus.cancelled);

    await tapOn(tester, find.text('Wallet'));
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('Cancelled'), findsOneWidget);
  });
}
