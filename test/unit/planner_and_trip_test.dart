import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/trip_agent.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/planner.dart';
import 'package:routewatch/simulator.dart';
import 'package:routewatch/trip.dart';
import '../helpers.dart';

const uni = 'COMSATS University';

/// Lets the agent's background work finish.
Future<void> settle() => Future.delayed(Duration.zero);

void main() {
  final blue = routes[0], orange = routes[1], green = routes[2];

  group('reading the request', () {
    test('finds place, time and preference', () {
      final goal = Goal.read('Get me to COMSATS University by 9, I hate walking');
      expect(goal.destination, uni);
      expect(clock(goal.arriveBy!), '9:00');
      expect(goal.preference, isA<LeastWalking>());
    });

    test('understands times', () {
      expect(Goal.readTime('9:30', 480), 570);
      expect(Goal.readTime('5', 480), 17 * 60);
      expect(Goal.readTime('2 pm', 480), 14 * 60);
      expect(Goal.readTime('soon', 480), isNull);
    });

    test('does not guess a place it does not know', () {
      expect(Goal.read('hello there').destination, isNull);
    });
  });

  group('simulator', () {
    test('gives arrival times', () {
      final sim = Simulator();
      final option = findOptions(sim, uni).firstWhere((o) => o.route == blue && clock(o.board) == '8:22');
      expect(clock(option.leave), '8:14');
      expect(clock(option.arrive), '8:50');
    });

    test('a delay moves that bus and the ones after it', () {
      final sim = Simulator();
      final next = sim.nextBuses(blue).first;
      sim.delay(blue, 16, fromBus: next + 1);
      expect(sim.delayOf(blue, next), 0);
      expect(sim.delayOf(blue, next + 1), 16);
      expect(sim.delayOf(blue, next + 2), 16);
    });

    test('a stopped bus stays still and raises an alert at once', () {
      final sim = Simulator()..breakDown(green);
      positions() => sim.buses().where((b) => b.route == green).map((b) => b.at).toList();
      final before = positions();
      expect(before, isNotEmpty);
      sim.tick(5);
      expect(positions(), before);
      expect(sim.alerts().single, contains('The Green bus has stopped. Take the'));
      expect(findOptions(sim, 'Blue Area').map((o) => o.route), isNot(contains(green)));
    });

    test('no trip ends after the day of the timetable', () {
      final sim = Simulator()..tick(20.5 * 60); // 4:30 in the morning
      final arrivals = [for (final r in routes) for (final o in findOptions(sim, r.stops.last.name)) o.arrive];
      expect(arrivals, isNotEmpty);
      expect(arrivals.every((time) => time <= Simulator.endTime), isTrue);
    });

    test('the clock is the real time in Islamabad', () {
      final utc = DateTime.now().toUtc().add(const Duration(hours: 5));
      final sim = Simulator()..start();
      addTearDown(sim.dispose);
      expect(clock(sim.now), anyOf(clock(utc.hour * 60 + utc.minute), clock(utc.hour * 60 + utc.minute - 1)));
    });

    test('a new day starts with every line on time', () {
      final sim = Simulator()
        ..delay(blue, 10)
        ..breakDown(green)
        ..day = 'yesterday'
        ..start();
      addTearDown(sim.dispose);
      expect(sim.day, islamabadTime().$1);
      expect(sim.alerts(), isEmpty);
    });
  });

  group('choosing a trip (strategies)', () {
    final options = findOptions(Simulator(), uni);
    test('fastest leaves as late as possible and still arrives in time', () {
      expect(Fastest().choose(options, 540)!.route, blue);
    });
    test('least walking and least crowded differ', () {
      expect(LeastWalking().choose(options, 540)!.route, orange);
      expect(LeastCrowded().choose(options, 540)!.route, blue);
    });
    test('with an impossible deadline it arrives as early as it can', () {
      expect(clock(Fastest().choose(options, 8 * 60)!.arrive), '8:38');
    });
    test('no options gives nothing', () => expect(Fastest().choose([], 540), isNull));
    test('a long walk is not worth a few minutes', () {
      final route = routes[0];
      final shortWalk = TripOption(route, 0, 2, 5, 2, 500, 522);
      final longWalk = TripOption(route, 1, 3, 5, 20, 506, 516);
      expect(Fastest().choose([longWalk, shortWalk], null), shortWalk);
      // A large saving is still worth the walk.
      final muchSooner = TripOption(route, 2, 3, 5, 20, 480, 490);
      expect(Fastest().choose([muchSooner, shortWalk], null), muchSooner);
    });
  });

  test('delay predictor: rain makes it worse', () {
    expect(predictDelay('Blue', 8, true), greaterThan(predictDelay('Blue', 8, false)));
  });

  group('agent', () {
    test('uses its tool and follows a sensible choice', () async {
      // Bus 3 arrives earlier, Bus 7 lets you leave later: both are fair picks.
      final llm = picks('green bus');
      final plan = await RouteWatchAgent(Simulator(), llm).plan('Blue Area by 9:30');
      expect(llm.calls, 2);
      expect(plan.option!.route, green);
      expect(plan.steps.first, startsWith('findRoutes'));
    });

    test('safety check: a clearly worse bus is replaced', () async {
      // Bus 12 leaves later than Bus 7 and still arrives earlier.
      final plan = await RouteWatchAgent(Simulator(), picks('Orange')).plan('Get me to COMSATS University by 9');
      expect(plan.option!.route, blue);
      expect(plan.steps.last, 'safety check chose Blue bus');
    });

    test('safety check: a made-up bus is ignored', () async {
      final plan = await RouteWatchAgent(Simulator(), picks('99')).plan('Get me to COMSATS University by 9');
      expect(plan.option!.route, blue);
      expect(plan.steps.last, 'safety check chose Blue bus');
    });

    test('works without a model', () async {
      final plan = await RouteWatchAgent(Simulator(), FakeLlm()).plan('Get me to COMSATS University by 9');
      expect(plan.option!.route, blue);
      expect(plan.message, contains('Leave by 8:14'));
    });

    test('asks where to go when it cannot tell', () async {
      final plan = await RouteWatchAgent(Simulator(), FakeLlm()).plan('hello');
      expect(plan.option, isNull);
      expect(plan.message, 'Where would you like to go?');
    });

    test('the model works out the reason, and the rider says which place', () async {
      useCityPlaces();
      final agent = RouteWatchAgent(Simulator(), FakeLlm([
        {'tool': 'studying', 'args': {}},
      ]));
      final plan = await agent.plan('my professor is waiting');
      expect((plan.message, plan.option), ('Which university?', null));
      expect(plan.choices!.map((p) => p.name), contains('Quaid-e-Azam University'));
      expect(plan.steps, ['understand(studying)']);
    });

    test('asks where to go when the model is unsure too', () async {
      final llm = FakeLlm([
        {'tool': 'findRoutes', 'args': {'destination': 'unknown'}},
        {'tool': 'finish', 'args': {'bus': '7'}},
      ]);
      final plan = await RouteWatchAgent(Simulator(), llm).plan('I hav');
      expect(plan.option, isNull);
    });

    test('stops if the model never finishes', () async {
      final llm = FakeLlm([{'tool': 'findRoutes', 'args': {}}]);
      final plan = await RouteWatchAgent(Simulator(), llm).plan('COMSATS University by 9');
      expect(llm.calls, 4);
      expect(plan.option, isNotNull);
    });
  });

  group('trip', () {
    late AppModel app;
    late TripController trip;

    Future<void> startTrip() async {
      app = AppModel(llm: FakeLlm());
      trip = app.trip;
      trip.start(await app.agent.plan('COMSATS University by 9'), 'COMSATS University by 9');
    }

    test('moves through its states', () async {
      await startTrip();
      expect(trip.state, isA<Planned>());
      app.sim.tick(14); // 8:14
      expect(trip.state, isA<Waiting>());
      app.sim.tick(8); // 8:22
      expect(trip.state, isA<Onboard>());
      app.sim.tick(28); // 8:50
      expect(trip.state, isA<Arrived>());
    });

    test('a delay makes it suggest another bus, and the rider can switch', () async {
      await startTrip();
      app.sim.delay(blue, 16, fromBus: trip.option!.bus);
      await settle();
      expect(trip.warning, 'Blue bus is late. You would arrive at 9:06.');
      expect(trip.suggestion!.route, orange);
      expect(clock(trip.suggestion!.arrive), '8:52');
      trip.switchBus();
      expect(trip.option!.route, orange);
      expect(trip.warning, isNull);
    });

    test('a small delay is not worth a warning', () async {
      await startTrip();
      app.sim.delay(blue, 5, fromBus: trip.option!.bus);
      expect(trip.warning, isNull);
      expect(clock(trip.option!.arrive), '8:55');
    });

    test('a broken bus does not "arrive"', () async {
      await startTrip();
      app.sim.breakDown(blue);
      await settle();
      expect(trip.warning, 'Blue bus has stopped.');
      app.sim.tick(60);
      expect(trip.state, isNot(isA<Arrived>()));
    });

    test('cannot start a trip on a bus that has left', () async {
      app = AppModel(llm: FakeLlm());
      final plan = await app.agent.plan('COMSATS University by 9');
      app.sim.tick(30);
      expect(app.trip.start(plan, 'COMSATS University by 9'), isFalse);
    });

    test('broken bus repaired on time clears stale stopped warning and suggestion', () async {
      await startTrip();
      final mine = trip.option!;
      app.sim.breakDown(mine.route);
      await settle();
      expect(trip.warning, 'Blue bus has stopped.');
      expect(trip.suggestion, isNotNull);

      app.sim.onTime(mine.route);
      await settle();
      expect(trip.warning, isNull);
      expect(trip.suggestion, isNull);

      app.sim.tick(60);
      expect(trip.state, isA<Arrived>());
    });

    test('broken bus repaired with delay updates warning from stopped to late', () async {
      await startTrip();
      final mine = trip.option!;
      app.sim.breakDown(mine.route);
      await settle();
      expect(trip.warning, 'Blue bus has stopped.');

      app.sim.tick(5);
      app.sim.delay(mine.route, 15, fromBus: mine.bus);
      await settle();
      expect(trip.warning, isNotNull);
      expect(trip.warning, startsWith('Blue bus is late.'));
      expect(trip.warning, isNot(contains('has stopped')));
    });

    test('delayed bus back on time clears warning and allows future warnings', () async {
      await startTrip();
      final mine = trip.option!;
      app.sim.delay(mine.route, 15, fromBus: mine.bus);
      await settle();
      expect(trip.warning, startsWith('Blue bus is late.'));
      expect(trip.suggestion, isNotNull);

      app.sim.onTime(mine.route);
      await settle();
      expect(trip.warning, isNull);
      expect(trip.suggestion, isNull);

      // A subsequent delay re-triggers the warning cleanly.
      app.sim.delay(mine.route, 15, fromBus: mine.bus);
      await settle();
      expect(trip.warning, startsWith('Blue bus is late.'));
    });
  });


}
