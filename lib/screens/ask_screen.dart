import 'package:flutter/material.dart';
import '../accounts.dart';
import '../agent.dart';
import '../data.dart';
import '../main.dart';
import '../planner.dart';
import '../theme.dart';
import '../trip_agent.dart';
import '../widgets.dart';
import 'booking_panel.dart';
import 'bus_badge.dart';
import 'place_picker.dart';

/// Ask RouteWatch for a trip in plain words.
class AskScreen extends StatefulWidget {
  final AppModel app;
  final VoidCallback onTripStarted, onShowMap;
  const AskScreen(this.app, {super.key, required this.onTripStarted, required this.onShowMap});

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  List<String> get examples => [
    'Get me to university by ${clock(((widget.app.sim.now / 60).ceil() + 1) * 60)}',
    'I-8 by van',
    'I am starving',
  ];
  final input = TextEditingController();
  final chat = <({String request, Plan? plan})>[]; // newest first
  final newest = GlobalKey(); // the latest question and its answer
  bool thinking = false;

  @override
  void initState() {
    super.initState();
    widget.app.question.addListener(askedElsewhere);
  }

  @override
  void dispose() {
    widget.app.question.removeListener(askedElsewhere);
    input.dispose();
    super.dispose();
  }

  void askedElsewhere() {
    final text = widget.app.question.value;
    if (text == null) return;
    widget.app.question.value = null;
    send(text);
  }

  void say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  void start(Plan plan, String request) {
    if (widget.app.trip.start(plan, request)) {
      widget.app.planned.value = null; // the map now follows the trip
      widget.onTripStarted();
    } else {
      say('That bus has left. Please ask again.');
    }
  }

  void save(Plan plan) {
    final commute = Commute(plan.option!.goal, plan.arriveBy);
    final saved = widget.app.accounts.current?.commutes ?? const <Commute>[];
    if (saved.any((c) => c.place.name == commute.place.name && c.arriveBy == commute.arriveBy)) {
      return say('This commute is already saved.');
    }
    widget.app.accounts.update((u) => u.commutes.add(commute));
    say('Saved in your profile.');
  }

  Future<void> send(String text) async {
    if (text.trim().isEmpty || thinking) return;
    input.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      thinking = true;
      chat.insert(0, (request: text, plan: null));
    });
    final plan = await widget.app.agent.plan(text);
    if (!mounted) return;
    if (plan.option != null) widget.app.planned.value = plan.option; // draw it on the map
    setState(() {
      thinking = false;
      chat[0] = (request: text, plan: plan);
    });
    // A long answer is read from its beginning.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = newest.currentContext;
      if (context != null) Scrollable.ensureVisible(context, alignment: 1);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Ask RouteWatch')),
        body: Column(children: [
          Expanded(
            child: chat.isEmpty
                ? _welcome()
                // A reversed list starts at the bottom, so the newest answer is in view.
                : ListView(reverse: true, padding: const EdgeInsets.all(16), children: [
                    for (final (i, message) in chat.indexed)
                      KeyedSubtree(key: i == 0 ? newest : null, child: _exchange(message.request, message.plan, latest: i == 0)),
                  ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: TextField(
              controller: input,
              onSubmitted: send,
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'Where do you want to go?',
                contentPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
                suffixIcon: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: IconButton(
                    tooltip: 'Send',
                    style: IconButton.styleFrom(backgroundColor: yellow),
                    icon: const Icon(Icons.arrow_upward, color: ink),
                    onPressed: () => send(input.text),
                  ),
                ),
              ),
            ),
          ),
        ]),
      );

  /// What the rider sees before the first question.
  Widget _welcome() => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Art('ask.png', size: 110, fallback: Logo(size: 64)),
            const SizedBox(height: 12),
            const Text('Where to, and by when?', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            for (final example in examples) ActionChip(label: Text(example), onPressed: () => send(example)),
          ]),
        ),
      );

  /// One question from the rider and the answer to it.
  Widget _exchange(String request, Plan? plan, {required bool latest}) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            margin: const EdgeInsets.only(left: 48, bottom: 10, top: 14),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(color: yellow, borderRadius: BorderRadius.circular(22)),
            child: Text(request, style: const TextStyle(color: ink, fontWeight: FontWeight.w600)),
          ),
        ),
        if (plan == null)
          const Text('Looking…', style: TextStyle(color: muted))
        else ...[
          Text(plan.message, style: const TextStyle(fontSize: 15, height: 1.4)),
          // The places to pick from go away once the rider has picked.
          if (latest)
            if (plan.choices case final choices?) _choices(plan, choices),
          if (plan.option case final o?) ..._trip(plan, o, request),
          if (plan.steps.isNotEmpty) _source(plan),
        ],
      ]);

  /// The agent does not guess: the rider taps the place they mean.
  Widget _choices(Plan plan, List<Place> choices) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(spacing: 8, children: [
          for (final place in choices)
            ActionChip(label: Text(place.name), onPressed: () => widget.app.goTo(place, plan.arriveBy)),
          ActionChip(avatar: const Icon(Icons.search), label: const Text('Search'), onPressed: () => _pick(plan)),
        ]),
      );

  Future<void> _pick(Plan plan) async {
    final place = await pickPlace(context, widget.app);
    if (place != null) widget.app.goTo(place, plan.arriveBy);
  }

  /// What to do with a suggested trip, and what else there is.
  List<Widget> _trip(Plan plan, TripOption o, String request) => [
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: FilledButton(onPressed: () => start(plan, request), child: const Text('Start trip'))),
          IconButton(
            tooltip: 'Show on map',
            icon: const Icon(Icons.map_outlined),
            onPressed: () {
              widget.app.planned.value = o;
              widget.onShowMap();
            },
          ),
          IconButton(tooltip: 'Save this commute', icon: const Icon(Icons.bookmark_add_outlined), onPressed: () => save(plan)),
        ]),
        const SizedBox(height: 8),
        BookingPanel(widget.app, o),
        const SizedBox(height: 8),
        for (final other in plan.others.take(1))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: SizedBox(width: 32, height: 32, child: BusBadge(other.route)),
            title: Text('Or ${other.label} at ${clock(other.board)}', style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('Arrive ${clock(other.arrive)} · Rs ${other.totalFare} · ${other.onFoot} min walk'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => start(Plan(plan.message, other, plan.arriveBy, plan.steps, goal: plan.goal), request),
          ),
      ];

  /// Who worked this out: the AI model, or the app's own rules. A tap shows each step.
  Widget _source(Plan plan) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: muted),
          onPressed: () => say('Agent steps: ${plan.steps.join('  →  ')}'),
          child: Text(plan.usedAi ? 'AI: ${ChatLlm.model}' : 'Planned by rules, without AI',
              style: const TextStyle(fontSize: 12)),
        ),
      );
}
