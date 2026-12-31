// Return buses, choosing where to start, and RouteWatch acting on its own.
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/main.dart';
import '../helpers.dart';

void main() {
  const atComsats = LatLng(33.6520, 73.1560);

  test('buses go both ways, so a rider at the end of a line can travel back', () async {
    final app = AppModel(llm: FakeLlm())..movePhone(atComsats);
    final plan = await app.agent.plan('take me to Blue Area');
    expect(plan.option!.from.name, 'COMSATS University');
    expect(plan.option!.route.name, 'Orange');
    expect(plan.option!.arrive, greaterThan(plan.option!.board));
  });

  test('the rider can start from the demo home instead of the phone', () async {
    final app = AppModel(llm: FakeLlm())..movePhone(atComsats);
    app.useDemoHome(true);
    final plan = await app.agent.plan('COMSATS University by 9');
    expect(plan.option!.from.name, 'G-9 Markaz');
    app.useDemoHome(false);
    expect((await app.agent.plan('COMSATS University by 9')).message, 'You are already at COMSATS University.');
  });

  Future<AppModel> onTrip() async {
    final app = AppModel(llm: FakeLlm());
    app.trip.start(await app.agent.plan('COMSATS University by 9'), 'COMSATS University by 9');
    return app;
  }

  test('on autopilot the agent switches buses by itself and says so', () async {
    final app = await onTrip();
    app.trip.setAutopilot(true);
    app.sim.delay(routes[0], 16, fromBus: app.trip.option!.bus);
    await Future.delayed(Duration.zero);
    expect(app.trip.option!.route.name, 'Orange');
    expect(app.trip.suggestion, isNull);
    expect(app.trip.warning, contains('I switched you to the Orange bus'));
    expect(app.trip.acted, isTrue);
  });

  test('without autopilot the agent only suggests', () async {
    final app = await onTrip();
    app.sim.delay(routes[0], 16, fromBus: app.trip.option!.bus);
    await Future.delayed(Duration.zero);
    expect(app.trip.option!.route.name, 'Blue');
    expect(app.trip.suggestion!.route.name, 'Orange');
  });
}
