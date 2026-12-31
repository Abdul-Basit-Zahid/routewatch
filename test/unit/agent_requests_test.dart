// Follow-ups, guessing why the rider is travelling, and explaining.
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/trip_agent.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/places.dart';
import 'package:routewatch/planner.dart';
import 'package:routewatch/simulator.dart';
import '../helpers.dart';

void main() {
  setUpAll(useCityPlaces);
  RouteWatchAgent newAgent([FakeLlm? llm]) => RouteWatchAgent(Simulator(), llm ?? FakeLlm());

  test('understands more ways of saying what matters', () {
    expect(Goal.read('COMSATS University in half an hour', now: 480).arriveBy, 510);
    expect(Goal.read('COMSATS University in 20 minutes', now: 480).arriveBy, 500);
    expect(Goal.read('be there by quarter to 9').arriveBy, 525);
    expect(Goal.read('half past 8 at COMSATS University').arriveBy, 510);
    expect(Goal.read('COMSATS University, my leg hurts').preference, isA<LeastWalking>());
    expect(Goal.read('I want a seat').preference, isA<LeastCrowded>());
    expect(Goal.read('COMSATS University but not the blue bus').avoid, {'Blue'});
    expect(Goal.read('no, I mean Blue Area').avoid, isEmpty);
  });

  test('a later and an earlier bus', () async {
    final agent = newAgent();
    final first = (await agent.plan('COMSATS University by 9')).option!;
    final later = (await agent.plan('a later one')).option!;
    expect(later.arrive, greaterThan(first.arrive));
    expect(later.to.name, 'COMSATS University');
    final earlier = (await agent.plan('earlier')).option!;
    expect(earlier.arrive, lessThan(later.arrive));
  });

  test('another bus, less walking and a new place keep the rest of the trip', () async {
    final agent = newAgent();
    final first = await agent.plan('COMSATS University by 9');
    final another = await agent.plan('another bus');
    expect(another.option!.route.name, isNot(first.option!.route.name));
    expect(another.arriveBy, 540);
    final less = await agent.plan('less walking');
    expect(less.goal!.preference, isA<LeastWalking>());
    expect(less.goal!.avoid, contains(first.option!.route.name));
    final area = await agent.plan('what about Blue Area instead');
    expect(area.option!.to.name, 'Blue Area');
    expect(area.arriveBy, 540);
  });

  test('a new request forgets the old one', () async {
    final agent = newAgent();
    await agent.plan('COMSATS University by 9 but not the blue bus');
    final next = await agent.plan('take me to Blue Area');
    expect(next.arriveBy, isNull);
    expect(next.goal!.avoid, isEmpty);
  });

  test('explains the choice without asking the model', () async {
    final agent = newAgent();
    final first = await agent.plan('COMSATS University by 9');
    final why = await agent.plan('Why this bus?');
    expect(why.message, startsWith('I chose the ${first.option!.route.label} because'));
    expect(why.message, contains('by 9:00'));
    expect(why.option!.sameBus(first.option!), isTrue);
  });

  test('a hungry rider is shown real restaurants, not sent to one', () async {
    final llm = FakeLlm([
      {'tool': 'eating', 'args': {}},
    ]);
    final plan = await newAgent(llm).plan('I am starving');
    expect((plan.message, plan.option), ('Where would you like to eat?', null));
    expect(plan.choices, hasLength(10));
    expect(plan.choices!.every((p) => p.address.startsWith('Restaurant')), isTrue);
  });

  test('"university" is a question, and the answer keeps the other wishes', () async {
    final agent = newAgent();
    final plan = await agent.plan('Get me to university by 9, I hate walking');
    expect((plan.message, plan.option, plan.arriveBy), ('Which university?', null, 540));
    final names = plan.choices!.map((p) => p.name);
    expect(names, containsAll(['COMSATS University', 'Quaid-e-Azam University', 'Allama Iqbal Open University']));
    final next = await agent.plan('COMSATS University');
    expect((next.option!.goal.name, next.arriveBy), ('COMSATS University', 540));
    expect(next.goal!.preference, isA<LeastWalking>());
  });

  test('small talk is not turned into a trip', () async {
    final llm = FakeLlm([
      {'tool': 'notATrip', 'args': {}},
    ]);
    for (final text in ['hello', 'what is the weather like', 'sing me a song']) {
      expect((await newAgent(llm).plan(text)).option, isNull, reason: text);
    }
  });

  test('every reason asks for a kind of place that the city has', () {
    for (final (kind, _) in reasons.values) {
      if (kind != null) expect(placesOf(kind, near: home), isNotEmpty, reason: kind);
    }
  });

  test('invalid hour in quarter/half deadline returns null without throwing', () {
    expect(Goal.read('be there by quarter to 25').arriveBy, isNull);
    expect(Goal.read('COMSATS University at half past 99').arriveBy, isNull);
  });

  test('"home" is the home stop from the profile, and without one the agent says so', () async {
    final llm = FakeLlm([
      {'tool': 'goingHome', 'args': {}},
      {'tool': 'findRoutes', 'args': {}},
      {'tool': 'finish', 'args': {'bus': 'Green'}},
    ]);
    final agent = newAgent(llm)..homeStop = 'F-10 Markaz';
    expect((await agent.plan('I am done for the day')).option!.to.name, 'F-10 Markaz');
    expect((await newAgent().plan('take me home')).message, 'I do not know your home yet. Choose it in Profile.');
  });

  test('the late warning is about the hour of the bus, not of the question', () async {
    final app = newApp();
    // Asked at 8, travelling at midday, when Bus 7 is usually less late.
    final plan = await app.agent.plan('COMSATS University by 1 pm, I hate walking');
    expect(plan.option!.route.name, 'Orange');
    expect(plan.message, isNot(contains('Heads up')));
  });
}
