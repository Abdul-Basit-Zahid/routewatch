// Accounts: registering, signing in and out, and what is remembered.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/main.dart';
import '../helpers.dart';

void main() {
  const email = 'sana@example.com', password = 'secret123';

  test('bad input is refused', () async {
    final accounts = Accounts();
    expect(await accounts.register('', email, password), 'Enter your name');
    expect(await accounts.register('Sana', 'sana@', password), 'Enter a valid email address');
    expect(await accounts.register('Sana', email, 'short1'), startsWith('Use 8'));
    expect(await accounts.register('Sana', email, 'lettersonly'), startsWith('Use 8'));
    expect(accounts.current, isNull);
    await accounts.register('Sana', email, password);
    expect(await accounts.register('Other', email, password), 'An account with this email already exists');
    expect(await accounts.signIn(email, 'secret124'), 'Wrong email or password');
    expect(await accounts.signIn('nobody@example.com', password), 'Wrong email or password');
  });

  test('a deleted account cannot sign in', () async {
    final accounts = Accounts();
    await accounts.register('Sana', email, password);
    await accounts.deleteAccount();
    expect(accounts.current, isNull);
    expect(await accounts.signIn(email, password), isNotNull);
  });

  test('"home" means the rider\'s home stop, and nothing carries over to the next user', () async {
    final accounts = Accounts();
    await accounts.register('Sana', email, password);
    final app = AppModel(llm: FakeLlm(), mapTiles: false, accounts: accounts);
    await accounts.update((u) => u.homeStop = 'F-10 Markaz');
    final plan = await app.agent.plan('take me home');
    expect(plan.option!.to.name, 'F-10 Markaz');
    app.trip.start(plan, 'take me home');

    await accounts.signOut();
    expect(app.trip.option, isNull); // nothing is left over for the next person
    expect(app.agent.last, isNull);
  });

  Future<void> show(WidgetTester tester, Accounts accounts) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RouteWatchApp(AppModel(llm: FakeLlm(), mapTiles: false, accounts: accounts)));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  }

  testWidgets('a new rider registers, sees no operator tabs, signs out and back in', (tester) async {
    await show(tester, Accounts());
    await tap(tester, find.text('New here? Create an account'));
    await tap(tester, find.text('Create account'));
    expect(find.text('Enter your name'), findsOneWidget);

    Future<void> type(String label, String value) => tester.enterText(find.widgetWithText(TextFormField, label), value);
    await type('Name', 'Sana Khan');
    await type('Email', email);
    await type('Password', password);
    await tap(tester, find.text('Create account'));
    expect(find.text('Near you'), findsOneWidget);
    expect(find.byTooltip('My routes'), findsNothing);

    await tap(tester, find.byTooltip('Profile'));
    expect(find.textContaining(email), findsOneWidget);
    await tap(tester, find.text('Sign out'));
    await type('Email', email);
    await type('Password', 'wrong0000');
    await tap(tester, find.text('Sign in'));
    expect(find.text('Wrong email or password'), findsOneWidget);
    await type('Password', password);
    await tap(tester, find.text('Sign in'));
    expect(find.text('Near you'), findsOneWidget);
  });

  testWidgets('the demo operator sees bookings and routes', (tester) async {
    await show(tester, Accounts());
    await tap(tester, find.text('Demo operator'));
    expect(find.byTooltip('My routes'), findsOneWidget);
    expect(find.byTooltip('Ask'), findsNothing);
  });

  testWidgets('a commute can be saved from an answer and planned from the profile', (tester) async {
    final accounts = signedIn(role: Role.rider);
    await show(tester, accounts);
    await tap(tester, find.byTooltip('Ask'));
    await tester.enterText(find.byType(TextField), 'COMSATS University by 9');
    await tap(tester, find.byTooltip('Send'));
    await tap(tester, find.byTooltip('Save this commute'));
    expect(accounts.current!.commutes.single.arriveBy, 9 * 60);
    await tap(tester, find.byTooltip('Profile'));
    await tap(tester, find.text('COMSATS University by 9:00'));
    expect(find.text('take me to COMSATS University by 9:00'), findsOneWidget);
  });
}
