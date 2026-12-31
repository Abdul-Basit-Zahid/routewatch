// RouteWatch's trip agent: it reads what a rider wants, looks at the buses and picks one.
import 'package:latlong2/latlong.dart';
import 'agent.dart';
import 'data.dart';
import 'places.dart';
import 'planner.dart';
import 'simulator.dart';

/// "Blue bus and Van 1"
String _labels(Iterable<String> lines, String joiner) => lines.map((l) => routeNamed(l).theLabel).join(' $joiner ');

/// What the rider wants, as far as simple rules can tell.
class Goal {
  final String? destination; // the name of a stop, or of one of the agent's spots
  final int? arriveBy;
  final RouteStrategy? preference;
  final Set<String> avoid; // lines the rider does not want
  final bool? van; // true: only vans, false: only buses
  const Goal(this.destination, this.arriveBy, this.preference, [this.avoid = const {}, this.van]);

  /// [now] is needed for "in 20 minutes".
  factory Goal.read(String text, {int now = 0}) {
    final t = text.toLowerCase();
    bool says(String pattern) => RegExp(pattern).hasMatch(t);
    // The longest name is the most exact. "H-8/4" is not the stop "H-8".
    bool mentions(Stop s) => says('(?:^|[^a-z0-9])${RegExp.escape(s.name.toLowerCase())}(?:\$|[^a-z0-9/])');
    final names = [for (final s in allStops) if (mentions(s)) s.name]..sort((a, b) => b.length - a.length);
    return Goal(
      names.firstOrNull,
      readDeadline(t, now),
      says(r'walk|tired|exhausted|hurt|heavy|bags|luggage')
          ? LeastWalking()
          : says(r'crowd|\bseat\b|packed')
              ? LeastCrowded()
              : says(r'cheap|low(est)? fare|save money')
                  ? Cheapest()
                  : null,
      {
        for (final r in routes)
          if (says('\\b(?:not|no|avoid|hate|without)\\b[^,.]{0,12}\\b${RegExp.escape(r.name.toLowerCase())}\\b(?! area)')) r.name,
      },
      says(r'\b(not|no|avoid|hate|without)\b[^,.]{0,12}\bvans?\b(?! \d)') || says(r'\b(by|only|take a) bus\b')
          ? false
          : says(r'(?<!not |no |without )\b(van|vans|hiace|wagon)\b')
              ? true
              : null,
    );
  }

  Goal to(String place) => Goal(place, arriveBy, preference, avoid, van);

  /// The same wishes, with those of [older] where this one says nothing.
  Goal over(Goal older) => Goal(destination ?? older.destination, arriveBy ?? older.arriveBy, preference ?? older.preference,
      {...older.avoid, ...avoid}, van ?? older.van);

  /// "by 9", "in half an hour", "quarter to 9".
  static int? readDeadline(String t, int now) {
    final wait = RegExp(r'\bin (\d+|an|half an) (min|hour)').firstMatch(t);
    if (wait != null) {
      final count = wait[1] == 'half an' ? 0.5 : double.tryParse(wait[1]!) ?? 1;
      return now + (wait[2] == 'hour' ? count * 60 : count).round();
    }
    final words = RegExp(r'\b(half past|quarter past|quarter to) (\d{1,2})').firstMatch(t);
    if (words != null) {
      final past = {'half past': 30, 'quarter past': 15, 'quarter to': -15}[words[1]]!;
      final hour = readTime(words[2], now - past);
      if (hour != null) return hour + past;
    }
    return readTime(RegExp(r'\b(?:by|before|at|make it)\s+(\d{1,2}(?::\d\d)?\s*(?:am|pm)?)\b').firstMatch(t)?.group(1), now);
  }

  /// "9", "9:30", "5 pm" -> the next time it is that late, in minutes. A plain "9" can be morning or evening.
  static int? readTime(String? text, int now) {
    final m = RegExp(r'(\d{1,2})(?::(\d\d))?\s*(am|pm)?').firstMatch(text?.toLowerCase() ?? '');
    if (m == null) return null;
    var hour = int.parse(m[1]!);
    final min = int.parse(m[2] ?? '0'), half = m[3];
    if (min > 59 || hour > 23) return null;
    if (half != null) hour = hour % 12 + (half == 'pm' ? 12 : 0);
    var time = hour * 60 + min;
    while (time < now) {
      time += half == null && hour <= 12 ? 12 * 60 : 24 * 60;
    }
    return time;
  }
}

class Plan {
  final String message;
  final TripOption? option;
  final int? arriveBy;
  final List<String> steps; // what the agent did
  final List<TripOption> others; // a van if the choice is a bus or the other way round, and the next best
  final Goal? goal; // what was asked for, remembered for follow-ups
  final List<Place>? choices; // when the agent has to ask: the places the rider can mean
  const Plan(this.message, this.option, this.arriveBy, this.steps, {this.others = const [], this.goal, this.choices});

  bool get usedAi => steps.any((s) => s.startsWith('finish(') || s.startsWith('understand('));
}

/// The reasons for a trip the model can recognise: the kind of place each one needs, and what to ask.
/// The agent never picks the place itself, because it cannot know it.
const reasons = <String, (String?, String)>{
  'studying': ('University', 'Which university?'),
  'eating': ('Restaurant', 'Where would you like to eat?'),
  'shopping': ('Mall', 'Where would you like to shop?'),
  'feelingIll': ('Hospital', 'Which hospital?'),
  'leavingTheCity': ('Station', 'Which station?'),
  'working': (null, 'Where do you work?'),
  'goingHome': (null, ''),
  'notATrip': (null, ''),
};

/// A few worked examples. They make a small model far more reliable.
const _examples = [
  ('I have to submit my assignment to my teacher', 'studying'),
  ('feeling peckish', 'eating'),
  ('job interview today', 'working'),
  ('I need new shoes', 'shopping'),
  ('going to see my cousin in Peshawar', 'leavingTheCity'),
  ('I am done for the day', 'goingHome'),
  ('good morning', 'notATrip'),
  ('my teacher is waiting for me', 'studying'),
  ('tell me a joke', 'notATrip'),
  ('I need to see a doctor', 'feelingIll'),
];

/// Words about the trip itself, so they do not begin the name of a place.
final _tripWord = RegExp(r"\b(i(?![- ]?\d)|i'm|me|my|it|this|that|there|be|get|go|going|arrive|leave|walk\w*|why|later|earlier|sooner|next|another|other|"
    r'different|one|instead|less|more|fast\w*|cheap\w*|crowd\w*|quiet\w*|seat|bus|van|by|not|no|avoid|without|home|make|'
    r'hello|hi|hey|good morning|thanks|thank you|weather)\b');

/// The place in "take me to Shifa Hospital by 9", or in just "Shifa Hospital". Null if there is none.
String? namedPlace(String text) {
  final asked = text
      .toLowerCase()
      .replaceFirst(RegExp(r'\s+(by|before|at|in) (\d|half|quarter|an ).*$|[.?!]+$'), '')
      .replaceFirst(RegExp(r',.*$|\s+(and i|but|because|instead|please|by (bus|van))\b.*$'), '')
      .trim();
  final after = RegExp(r'^.*\b(?:to|at|reach|near|about)\s+(?:the\s+)?(.{2,})$').firstMatch(asked)?.group(1);
  if (after != null) return after.startsWith(_tripWord) ? null : after;
  return asked.length < 2 || asked.split(' ').length > 5 || asked.contains(_tripWord) ? null : asked;
}

const shortWalk = 12; // minutes: closer than this and nobody needs a bus

class RouteWatchAgent {
  final Simulator sim;
  final Llm llm;
  LatLng? from; // where the rider is; null means the demo home
  Plan? last; // the rider's last trip, so "a later one" makes sense
  Map<String, int> walks = const {}; // minutes along real streets to the stops near [from]
  final spots = <String, Spot>{}; // places the rider chose that are not stops, by name
  Future<List<Spot>?> Function(String words)? searchOnline; // null without internet
  Goal? _open; // what was asked for, while the rider still has to say which place
  String homeStop = ''; // the rider's own home stop, from their account
  RouteWatchAgent(this.sim, this.llm);

  /// [known] is used when re-planning, when we already know what the rider wants.
  /// [at] is where the rider changes, if they are on the way already.
  Future<Plan> plan(String request, {Goal? known, LatLng? at}) async {
    final start = from ?? at, walks = from == null ? const <String, int>{} : this.walks;
    final text = request.toLowerCase();
    bool says(String pattern) => RegExp(pattern).hasMatch(text);
    final open = _open;
    _open = null;
    final steps = <String>[];
    // Which of these places? The rider's other wishes wait for the answer.
    Plan ask(String question, List<Place> choices, Goal wishes) {
      _open = wishes;
      return Plan(question, null, wishes.arriveBy, steps, choices: choices);
    }

    // A chosen place is mentioned by its exact name. That name is not searched for other words.
    var spot = spots.values.where((s) => text.contains(s.name.toLowerCase())).firstOrNull;
    var said = known ?? Goal.read(spot == null ? request : text.replaceAll(spot.name.toLowerCase(), ''), now: sim.now.toInt());
    final name = known == null && spot == null && said.destination == null ? namedPlace(text) : null;
    var lost = false;
    if (name != null) {
      var found = placesCalled(name, near: start ?? home);
      if (found.isEmpty) found = await searchOnline?.call(name) ?? const [];
      final kind = kindCalled(name);
      if (found.length > 1) return ask(kind == null ? 'Which one?' : 'Which ${kind.toLowerCase()}?', found, said);
      lost = found.isEmpty;
      for (final place in found) {
        place is Spot ? spot = place : said = said.to(place.name);
      }
    }
    if (spot != null) {
      if (spot.walks.isEmpty && searchOnline != null) spot = await withWalks(spot);
      spots[spot.name] = spot;
      said = said.to(spot.name);
    }
    if (open != null && said.destination != null) said = said.over(open);
    final before = known == null ? last : null;

    // A follow-up is short and changes something about the last trip.
    final why = says(r'\bwhy\b');
    final later = says(r'\b(later|next one|after that)\b');
    final earlier = says(r'\b(earlier|sooner)\b');
    final another = says(r'\b(another|different|other) (bus|van|one)\b|not (that|this) (bus|van|one)');
    final followUp = before != null &&
        !lost && // a new place that was not found must not lead to the old one
        (said.destination == null
            ? text.split(' ').length <= 7 &&
                (why || later || earlier || another || said.arriveBy != null || said.preference != null || said.avoid.isNotEmpty || said.van != null)
            : says(r'instead|what about|how about'));
    if (followUp && why) return _explain(before);

    final wishes = followUp ? said.over(before.goal!) : said;
    var destination = wishes.destination;
    final arriveBy = wishes.arriveBy, preference = wishes.preference, van = wishes.van;
    final avoid = {...wishes.avoid, if (followUp && another) before.option!.route.name};
    var modelOff = false;
    var goingHome = destination == null && says(r'\bhome\b');

    // The rider named no place, so the model works out why they are travelling, and the agent asks which place.
    if (destination == null && !goingHome && !says(r'\b(hello|hi|hey|thanks|thank you|weather)\b')) {
      try {
        final reason = await _guessReason(request);
        steps.add('understand($reason)');
        goingHome = reason == 'goingHome';
        final (kind, question) = reasons[reason] ?? (null, '');
        if (question != '') return ask(question, kind == null ? const [] : placesOf(kind, near: start ?? home), wishes);
      } catch (_) {
        modelOff = true;
        steps.add('AI model not available, using rules');
      }
    }
    if (goingHome) {
      if (homeStop == '') return Plan('I do not know your home yet. Choose it in Profile.', null, arriveBy, steps);
      destination = homeStop;
    }

    final place = destination;
    if (place == null) {
      return Plan(lost ? 'I could not find "$name". Try another name, or tap the place on the map.' : 'Where would you like to go?',
          null, null, steps);
    }
    if (arriveBy != null && arriveBy > Simulator.endTime) {
      return Plan('${clock(arriveBy)} is tomorrow, and I plan only for today. Ask me again in the morning.', null, null, steps);
    }
    final goal = Goal(place, arriveBy, preference, avoid, van);

    final target = spots[place];
    final straight = target == null ? null : (metresBetween(start ?? home, target.at) * detour / walkSpeed).ceil();
    if (straight != null && straight <= shortWalk) {
      return Plan('$place is only $straight min on foot, so you need no bus.', null, arriveBy, steps);
    }
    if (start case final at? when allStops.any((s) => s.name == place && metresBetween(at, s.at) < 300)) {
      return Plan('You are already at $place.', null, arriveBy, steps);
    }
    if (start == null &&
        sampleRoutes.any((r) => metresBetween(home, r.stops[r.homeStop].at) <= maxWalk && r.stops[r.homeStop].name == place)) {
      return Plan('You are already at home.', null, arriveBy, steps);
    }

    List<TripOption> find() =>
        findOptions(sim, place, spot: target, from: start, walks: walks,
            allowed: (r) => !avoid.contains(r.name) && (van == null || r.van == van));

    // "Later" and "earlier" move from the last bus; there is nothing for the model to decide.
    if (followUp && (later || earlier)) {
      final old = before.option!.refresh(sim);
      final found = find().where((o) => later ? o.arrive > old.arrive : o.arrive < old.arrive).toList()
        ..sort((a, b) => later ? a.arrive - b.arrive : b.arrive - a.arrive);
      if (found.isEmpty) {
        return Plan('There is no ${later ? 'later' : 'earlier'} one you can still catch.', before.option,
            before.arriveBy, steps, others: before.others, goal: before.goal);
      }
      steps.add('findRoutes($place) → ${later ? 'next' : 'earlier'} bus');
      return _answer(found.first, goal, find(), steps, remember: true);
    }

    final choice = modelOff ? null : await _askModel(request, place, arriveBy, find, steps);
    final options = find();
    final strategy = preference ?? Fastest();
    var best = strategy.choose(options, arriveBy);
    final sameStop = target != null && closestStop(start ?? home) == closestStop(target.at);
    if (straight != null && (best == null ? sameStop : straight <= best.onFoot)) {
      return Plan('$place is $straight min on foot, and no bus or van makes that walk shorter.', null, arriveBy, steps);
    }
    if (best == null) {
      final without = avoid.isEmpty ? 'right now' : 'without ${_labels(avoid, 'or')}';
      return Plan('No ${van == true ? 'van' : 'bus'} can take you to $place $without.', null, arriveBy, steps);
    }

    // Guardrail: use the model's pick only if it is on time, and no other bus
    // lets the rider leave later and still arrive just as early.
    final picked = strategy.choose(options.where((o) => o.route.name == choice).toList(), arriveBy);
    final sensible = picked != null &&
        arriveBy != null &&
        picked.safelyBy(arriveBy) &&
        !options.any((o) => o.leave > picked.leave && o.arrive <= picked.arrive);
    if (sensible && preference == null) {
      best = picked;
    } else if (choice != null && best.route.name != choice) {
      steps.add('safety check chose ${best.route.label}');
    }
    return _answer(best, goal, options, steps, remember: known == null);
  }

  Plan _answer(TripOption chosen, Goal goal, List<TripOption> options, List<String> steps,
      {required bool remember}) {
    final others = options.where((o) => !o.sameBus(chosen)).toList()..sort((a, b) => a.arrive - b.arrive);
    final otherKind = Fastest().choose(others.where((o) => o.route.van != chosen.route.van).toList(), goal.arriveBy);
    final plan = Plan(_describe(chosen, goal.arriveBy), chosen, goal.arriveBy, steps,
        others: {?otherKind, ...others}.take(2).toList(), goal: goal);
    if (remember) last = plan;
    return plan;
  }

  /// Lets the model look up the buses and pick one. Returns its colour, or null if the model is off.
  Future<String?> _askModel(
      String request, String place, int? arriveBy, List<TripOption> Function() find, List<String> steps) async {
    final findRoutes = AgentTool(
      'findRoutes',
      'findRoutes {} - the buses to where the rider wants to go\n'
          'finish {"bus": colour of the best bus in the findRoutes result}',
      (_) {
        final options = find();
        // One trip per route keeps the answer small enough for a small model.
        return [
          for (final route in routes)
            if (Fastest().choose(options.where((o) => o.route.name == route.name).toList(), arriveBy) case final o?)
              {
                'bus': o.route.name,
                'leave': clock(o.leave),
                'arrive': clock(o.arrive),
                'onTime': arriveBy == null || o.safelyBy(arriveBy),
                'walkMinutes': o.onFoot,
                'changes': o.rides.length - 1,
                'crowd': crowdWords[o.crowd],
              },
        ];
      },
    );
    final agent = Agent(
      llm,
      'You are RouteWatch, a bus trip planner. First call findRoutes. Then call finish with the best bus.',
      [findRoutes],
    );
    String? choice;
    try {
      final reply = '${(await agent.run('It is ${clock(sim.now)}. $request', steps))['bus']}';
      // "blue", "Blue" and "Blue bus" all mean the Blue bus.
      final named = [for (final r in routes) if (reply.toLowerCase().contains(r.name.toLowerCase())) r.name];
      choice = named.isEmpty ? reply : named.reduce((a, b) => a.length >= b.length ? a : b);
    } catch (_) {
      steps.add('AI model not available, using rules');
    }
    // The model likes to invent search words: show what was really searched.
    for (var i = 0; i < steps.length; i++) {
      if (steps[i].startsWith('findRoutes(')) steps[i] = 'findRoutes($place)';
    }
    return choice;
  }

  /// Asks the model why the rider is travelling. The answer is one of the [reasons].
  Future<String> _guessReason(String request) async {
    final reply = await llm.next([
      {'role': 'system', 'content': 'A bus rider says something. What is the reason for their trip?'},
      for (final (said, reason) in _examples) ...[
        {'role': 'user', 'content': said},
        {'role': 'assistant', 'content': '{"tool":"$reason","args":{}}'},
      ],
      {'role': 'user', 'content': request},
    ], reasons.keys.toList());
    return '${reply['tool']}';
  }

  /// "Why this one?" is answered from the data, so it is always true.
  Plan _explain(Plan plan) {
    final o = plan.option!;
    final goal = plan.goal!;
    final deadline = goal.arriveBy;
    final main = switch (goal.preference) {
      LeastWalking() => 'it has the shortest walk',
      LeastCrowded() => 'it is the least crowded',
      Cheapest() => 'it is the cheapest, at Rs ${o.totalFare}',
      _ when deadline != null && o.arrive <= deadline =>
        'you can leave at ${clock(o.leave)} and still be there by ${clock(deadline)}',
      _ => 'it gets you there first',
    };
    final delay = o.usualDelay;
    final next = plan.others.where((x) => x.route.name != o.route.name).firstOrNull;
    final message = [
      'I chose ${o.route.theLabel} because $main.',
      'You walk ${o.onFoot} min, it is ${crowdWords[o.crowd].toLowerCase()} and '
          '${delay <= 1 ? 'on time' : 'about $delay min late'} at this hour.',
      if (next != null) '${capital(next.route.theLabel)} would get you there at ${clock(next.arrive)}, with a ${next.onFoot} min walk.',
      if (goal.avoid.isNotEmpty) 'I left out ${_labels(goal.avoid, 'and')}, as you asked.',
    ].join(' ');
    return Plan(message, o, deadline, ['explain(${o.route.name})'], others: plan.others, goal: goal);
  }

  /// The sentence is built from real data, so the numbers are never invented.
  String _describe(TripOption o, int? arriveBy) {
    final end = o.route.stops.last;
    final towards = end == o.to ? '' : ' (towards ${end.name})';
    final last = o.rides.last;
    final changes = [
      for (final ride in o.rides)
        if (ride.then case final next?)
          ' Get off at ${ride.to.name}, ${next.walk == 0 ? '' : 'walk ${next.walk} min to ${next.from.name} '}'
              'and take ${next.route.theLabel} at ${clock(next.board)}.',
      if (last.spot != null) ' Get off at ${last.to.name} and walk ${last.walkOn} min.'
    ].join();
    var message = 'To ${o.goal.name}: take ${o.route.theLabel} at ${clock(o.board)} from ${o.from.name}$towards.$changes '
        'Leave by ${clock(o.leave)} and you will arrive at ${clock(o.arrive)}.';
    if (last.walkOn > 30) message += ' No stop is closer than that long walk.';
    if (arriveBy != null && o.arrive > arriveBy) message += ' That is after ${clock(arriveBy)}.';
    if (o.usualDelay >= 6) {
      message += arriveBy != null && o.safelyBy(arriveBy)
          ? ' It often runs ${o.usualDelay} min late at that hour, so I left time for that.'
          : ' Heads up: this route is often ${o.usualDelay} min late at that hour.';
    }
    return message;
  }
}
