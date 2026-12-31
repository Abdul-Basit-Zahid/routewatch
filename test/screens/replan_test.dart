import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/main.dart';
import '../helpers.dart';

void main() {
  setUpAll(useCityPlaces);
  testWidgets('rider plans a trip, the bus is delayed, and switches bus', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    final app = AppModel(llm: FakeLlm(), mapTiles: false, accounts: signedIn());
    await tester.pumpWidget(RouteWatchApp(app));
    expect(find.text('Near you'), findsOneWidget);

    Future<void> tapTab(String name) async {
      await tester.tap(find.byTooltip(name));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> tap(String text) async {
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    await tapTab('Ask');
    await tap('Get me to university by 9:00');
    await tap('COMSATS University'); // the agent asked which one
    expect(find.textContaining('take the Blue bus at 8:22'), findsOneWidget);
    await tap('Start trip');
    expect(find.text('Leave in 14 min'), findsOneWidget);

    await tapTab('Profile');
    await tester.scrollUntilVisible(find.text('Demo tools'), 200, scrollable: find.byType(Scrollable).last);
    await tap('Demo tools');
    await tap('Delay Blue bus');
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tapTab('My trip');
    expect(find.text('Blue bus is late. You would arrive at 9:06.'), findsOneWidget);
    await tap('Switch to Orange bus');
    expect(find.textContaining('Orange bus: G-9 Main Road'), findsOneWidget);

  });
}
