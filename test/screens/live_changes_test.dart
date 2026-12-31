// What the trip and sign-up screens show when something changes.
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/accounts.dart';
import '../helpers.dart';

void main() {
  testWidgets('My trip says so when the bus breaks down', (tester) async {
    final app = newApp(role: Role.rider);
    final plan = await app.agent.plan('COMSATS University by 9');
    app.trip.start(plan, 'COMSATS University by 9');
    final o = app.trip.option!;

    await showApp(tester, app);
    await tapOn(tester, find.byTooltip('My trip'));

    expect(find.text('${o.route.label} has stopped'), findsNothing);
    expect(find.textContaining('Leave in '), findsOneWidget);

    app.sim.breakDown(o.route);
    await tester.pumpAndSettle();

    expect(find.text('${o.route.label} has stopped'), findsOneWidget);
    expect(find.text('${o.route.label} has stopped.'), findsOneWidget);
  });

  testWidgets('back steps out of signing up instead of closing the app', (tester) async {
    await showApp(tester, newApp());
    await tapOn(tester, find.text('New here? Create an account'));
    expect(find.text('Name'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
  });
}
