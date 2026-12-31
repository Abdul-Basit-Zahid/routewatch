// The trip the rider is on: its current state, and re-planning when needed.
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'trip_agent.dart';
import 'data.dart';
import 'planner.dart';

/// State pattern: each state knows when the next one starts.
abstract class TripState {
  const TripState();
  TripState next(TripOption t, double now) => this;
}

class Planned extends TripState {
  const Planned();
  @override
  TripState next(TripOption t, double now) => now >= t.leave ? const Waiting().next(t, now) : this;
}

class Waiting extends TripState {
  const Waiting();
  @override
  TripState next(TripOption t, double now) => now >= t.board ? const Onboard().next(t, now) : this;
}

class Onboard extends TripState {
  const Onboard();
  @override
  TripState next(TripOption t, double now) => now >= t.off ? const Arrived() : this;
}

class Arrived extends TripState {
  const Arrived();
}

class TripController extends ChangeNotifier {
  final RouteWatchAgent agent;
  TripController(this.agent) {
    agent.sim.addListener(update); // Observer: react to every bus update
  }

  TripOption? option; // the ride the rider is on, with those that follow
  TripOption? first; // the ride the trip began with
  TripState state = const Planned();
  LatLng? changedAt; // where the rider got off to change; null on the first ride
  int? arriveBy;
  String? warning; // shown to the rider
  TripOption? suggestion; // a better bus, if there is one
  void Function(TripOption from, TripOption to)? onSwitch; // so that booked seats can follow
  bool autopilot = false; // the rider lets the agent act without asking
  bool acted = false; // the message on screen reports something already done
  String _request = '';
  Goal? _goal; // kept so re-planning respects "less walking" or "not Blue"
  int _warned = 0; // 0: nothing yet, 1: late, 2: stopped
  int _promisedArrival = 0;
  int _search = 0; // the newest search for a better bus; answers to older ones are ignored

  /// What the rider should do right now, or null if there is nothing to do.
  String? get prompt {
    final o = option;
    if (o == null) return null;
    return switch (state) {
      Waiting() when o.walk == 0 => 'Wait at ${o.from.name}. ${capital(o.route.theLabel)} comes at ${clock(o.board)}.',
      Waiting() => 'Time to leave: walk to ${o.from.name}. Your ${o.route.kind} comes at ${clock(o.board)}.',
      Onboard() => o.off - agent.sim.now <= 3
          ? 'Get off soon: ${o.to.name} is coming up.${o.then == null ? '' : ' Change there to ${o.then!.route.theLabel}.'}'
          : 'Get on ${o.route.theLabel} now.',
      Arrived() => o.spot == null
          ? 'You have arrived at ${o.to.name}.'
          : 'Get off at ${o.to.name}. ${o.goal.name} is ${o.walkOn} min on foot.',
      _ => null,
    };
  }

  /// Returns false if the planned bus has already left.
  bool start(Plan plan, String request) {
    if (plan.option!.refresh(agent.sim).board < agent.sim.now) return false;
    _request = request;
    _goal = plan.goal;
    arriveBy = plan.arriveBy;
    changedAt = null;
    first = plan.option;
    _follow(plan.option!);
    return true;
  }

  /// Watches a ride the rider already holds a seat on, as if the trip had been planned here.
  void resume(TripOption booked) {
    _request = 'take me to ${booked.goal.name}';
    _goal = null;
    arriveBy = null;
    changedAt = null;
    first = booked;
    _follow(booked);
  }

  void setAutopilot(bool value) {
    autopilot = value;
    if (value && suggestion != null) _switchItself(warning ?? '');
    notifyListeners();
  }

  /// The agent takes the better bus without asking, then says what it did.
  void _switchItself(String problem) {
    final better = suggestion!;
    onSwitch?.call(option!, better);
    _follow(better);
    acted = true;
    warning = '$problem I switched you to ${better.route.theLabel} at ${clock(better.board)} from ${better.from.name}. '
        'Arrive ${clock(better.arrive)}, leave by ${clock(better.leave)}.';
  }

  void _follow(TripOption chosen) {
    option = chosen;
    state = changedAt == null ? const Planned() : const Waiting();
    _warned = 0;
    _forgetMessage();
    _promisedArrival = chosen.arrive;
    update();
  }

  void update() {
    if (option == null || state is Arrived) return;
    final sim = agent.sim;
    final before = option!;
    final trip = option = before.refresh(sim);
    for (final (i, ride) in trip.rides.indexed.skip(1)) {
      if (!ride.sameBus(before.rides[i])) onSwitch?.call(before.rides[i], ride); // the one before would be missed
    }
    final stopped = sim.isStopped(trip.route);
    if (!stopped) state = state.next(trip, sim.now);

    if (state is Arrived && trip.then != null) {
      changedAt = trip.to.at;
      return _follow(trip.then!);
    }

    // Late means: worse than we promised, and past the rider's deadline.
    final late = trip.arrive > max(arriveBy ?? _promisedArrival + 4, _promisedArrival);
    final problem = state is Arrived ? 0 : stopped ? 2 : late ? 1 : 0;
    if (problem == 0 && _warned > 0) {
      _warned = 0;
      _forgetMessage();
    } else if (problem != _warned) {
      _warned = problem; // it became late, stopped, or was repaired but is still late
      _replan(stopped);
    }

    if (state is Onboard) {
      suggestion = null; // too late to change buses
    } else if (suggestion case final better? when _missed(better)) {
      suggestion = null;
      _replan(stopped); // look again
    }
    notifyListeners();
  }

  /// True if the rider can no longer catch this bus.
  bool _missed(TripOption o) =>
      agent.sim.isStopped(o.route) || o.refresh(agent.sim).board - o.walk < agent.sim.now;

  /// The agent notices the problem and looks for a better bus on its own.
  Future<void> _replan(bool stopped) async {
    _forgetMessage();
    final search = _search;
    final current = option!;
    final problem = stopped
        ? '${current.route.label} has stopped.'
        : '${current.route.label} is late. You would arrive at ${clock(current.arrive)}.';
    warning = problem;
    if (state is Onboard) return; // already on board, so there is nothing to change
    notifyListeners();
    final plan = await agent.plan(
      '$_request. $problem Find another way to ${current.goal.name}.',
      known: Goal(current.goal.name, arriveBy, _goal?.preference, _goal?.avoid ?? const {}, _goal?.van),
      at: changedAt,
    );
    // The rider may have ended, changed, boarded, or the bus may have recovered while thinking.
    if (search != _search || option == null || !option!.sameBus(current) || state is Onboard) return;
    final better = plan.option;
    if (better != null && !better.sameBus(current)) {
      suggestion = better;
      if (autopilot) _switchItself(problem);
    }
    notifyListeners();
  }

  void switchBus() {
    final better = suggestion;
    if (better == null) return;
    onSwitch?.call(option!, better);
    _follow(better);
  }

  void keep() => _clearMessage();

  void end() {
    option = null;
    changedAt = null;
    _clearMessage();
  }

  void _clearMessage() {
    _forgetMessage();
    notifyListeners();
  }

  void _forgetMessage() {
    _search++;
    warning = null;
    suggestion = null;
    acted = false;
  }

  @override
  void dispose() {
    agent.sim.removeListener(update);
    super.dispose();
  }
}
