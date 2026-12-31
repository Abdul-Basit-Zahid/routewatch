import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import 'accounts.dart';
import 'agent.dart';
import 'bookings.dart';
import 'data.dart';
import 'database.dart';
import 'location.dart';
import 'online.dart';
import 'places.dart';
import 'planner.dart';
import 'polar.dart';
import 'route_book.dart';
import 'sample_data.dart';
import 'screens/ask_screen.dart';
import 'screens/auth_screen.dart';
import 'screens/checkout_screen.dart';
import 'screens/conductor_screen.dart';
import 'screens/map_screen.dart';
import 'screens/operator_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/trip_screen.dart';
import 'simulator.dart';
import 'theme.dart';
import 'trip.dart';
import 'trip_agent.dart';
import 'walking.dart';
import 'widgets.dart';

/// Everything the screens share.
class AppModel {
  final Simulator sim;
  final bool mapTiles; // turned off in tests, which have no internet
  final Accounts accounts;
  final RouteBook routeBook;
  late final Bookings bookings;
  late final Online online;
  final Polar polar;
  final CheckoutView checkout; // tests use a pretend page
  late final RouteWatchAgent agent;
  late final TripController trip;
  String? _user; // who was signed in last
  LatLng? _walksFrom; // where the walks to the stops were last looked up

  final phone = ValueNotifier<LatLng?>(null); // where the phone is, if known
  final heading = ValueNotifier<double?>(null); // radians clockwise from north
  final planned = ValueNotifier<TripOption?>(null); // a plan to look at on the map
  final demoHome = ValueNotifier(false); // the rider chose the demo home over the phone
  final question = ValueNotifier<String?>(null); // asked from another screen
  final chosen = ValueNotifier<Place?>(null); // a place the rider chose to start from

  AppModel({
    Llm? llm,
    Simulator? simulator,
    Accounts? accounts,
    AppDatabase? db,
    this.polar = const Polar(),
    this.checkout = checkoutWebView,
    this.mapTiles = true,
    String serverUrl = Online.defaultUrl,
  }) : sim = simulator ?? Simulator(),
       routeBook = RouteBook(db), // before the accounts and bookings, which are about its stops
       accounts = accounts ?? Accounts(db) {
    final past = db?.loaded('past_trips') ?? const [];
    if (past.isNotEmpty) history = [for (final row in past) PastTrip.fromRow(row)];
    bookings = Bookings(sim, db);
    online = Online(this.accounts, sim, routeBook, bookings, url: serverUrl);
    final brain = llm ?? const ChatLlm();
    agent = RouteWatchAgent(sim, brain)..searchOnline = mapTiles ? searchCity : null;
    trip = TripController(agent)
      ..onSwitch = (from, to) {
        if (this.accounts.current case final me?) _moveTickets(me, from, to);
      };
    trip.addListener(_getOn);
    bookings.addListener(_closeCancelled);
    sim.onNewDay = () {
      planned.value = null;
      trip.end();
    };
    this.accounts.addListener(_applyAccount);
    _applyAccount();
  }

  Booking? _ticketFor(TripOption? o) => switch ((accounts.current, o)) {
    (final me?, final o?) => bookings.activeFor(me.email, o.route, o.bus),
    _ => null,
  };

  Booking? get _ticket => _ticketFor(trip.option);

  /// The bus or van the rider is waiting for or riding, and the stop where they get on:
  /// the one of the trip, or else the one they hold a seat on.
  ({BusTrip bus, int stop})? get myBus {
    if (trip.option case final o? when trip.state is! Arrived) return (bus: (o.route, o.bus), stop: o.fromStop);
    final me = accounts.current;
    final held = me == null ? null : bookings.held(me.email);
    return held == null ? null : (bus: (held.route, held.bus), stop: held.fromStop);
  }

  String? _seat; // the booking that opened the trip on My trip

  /// My trip also shows a seat booked from the map: what to do next, and the fare on getting on.
  void followSeat() {
    final me = accounts.current;
    final held = me == null ? null : bookings.held(me.email);
    if (held == null) return;
    if (trip.state is! Arrived && (trip.option?.rides.any((r) => held.isOn(r.route, r.bus)) ?? false)) return;
    final seats = bookings.all.where((b) => b.active && b.riderEmail == held.riderEmail && b.trip == held.trip).toList()
      ..sort((a, b) => a.boardTime - b.boardTime);
    TripOption? rides;
    for (var i = seats.length - 1; i >= 0; i--) {
      final b = seats[i], stop = b.route.stops[b.fromStop];
      final before = i == 0 ? agent.from ?? home : seats[i - 1].route.stops[seats[i - 1].toStop].at;
      final walk = before == stop.at ? 0 : walkMinutes(before, stop, i == 0 ? agent.walks : const {});
      rides = TripOption(b.route, b.bus, b.fromStop, b.toStop, walk, 0, 0, then: rides);
    }
    _seat = held.id;
    trip.resume(rides!.refresh(sim));
  }

  /// A trip that a seat opened closes again when that seat is cancelled.
  void _closeCancelled() {
    final me = accounts.current;
    final seat = bookings.all.where((b) => b.id == _seat).firstOrNull;
    if (me == null || seat?.status != BookingStatus.cancelled || bookings.held(me.email) != null) return;
    _seat = null;
    if (trip.option?.rides.any((r) => seat!.isOn(r.route, r.bus)) ?? false) trip.end();
  }

  /// The rider takes another bus. Rides that the new way does not need are cancelled.
  Future<void> _moveTickets(Account me, TripOption from, TripOption to) async {
    for (final ride in [...?from.then?.rides]) {
      if (!to.rides.any(ride.sameBus)) await _cancel(ride);
    }
    await bookings.move(me, from, to);
  }

  Future<void> _cancel(TripOption ride) async {
    if (_ticketFor(ride) case final ticket?) await bookings.cancel(ticket);
  }

  /// Pays the fare when the trip says the rider is on board.
  void _getOn() {
    if (trip.state is Onboard && _ticket != null) bookings.board(_ticket!);
  }

  /// The rider is done with this trip, and so with its booking.
  Future<void> endTrip() async {
    final ticket = _ticket;
    final later = [...?trip.option?.then?.rides];
    trip.end();
    if (ticket != null) await bookings.finish(ticket);
    for (final ride in later) {
      await _cancel(ride);
    }
  }

  /// Autopilot is what Premium buys. It stays free until payments are set up.
  bool get canAutopilot => !polar.sellsPremium || (accounts.current?.premium ?? false);

  /// Signs in to a demo account.
  Future<void> useDemo(Role role) async {
    await accounts.useDemo(role);
    await online.refresh();
  }

  /// The operator stops one of their routes for good.
  Future<void> closeRoute(BusRoute route) async {
    await routeBook.close(route);
    await bookings.routeClosed(route);
  }

  /// Removes the signed-in user and everything the app kept about them.
  Future<void> deleteAccount() async {
    final me = accounts.current;
    if (me == null) return;
    await online.forget();
    await routeBook.receiveVehicles({me.email: null});
    for (final route in routeBook.of(me.email).where((r) => r.made)) {
      await closeRoute(route);
    }
    await bookings.forget(me.email);
    await accounts.deleteAccount();
  }

  /// Gives RouteWatch the rider's home stop, and clears the last rider's trip
  /// when somebody else signs in.
  void _applyAccount() {
    final user = accounts.current;
    agent.homeStop = user?.homeStop ?? '';
    if (!canAutopilot) trip.autopilot = false;
    if (user?.email == _user) return;
    _user = user?.email;
    agent.last = null;
    agent.spots.clear();
    planned.value = null;
    question.value = null;
    trip.autopilot = false;
    trip.end();
    startAt(null);
    if (user == null) return;
    bookings.wallet.checkUnfinished(polar, user.email);
    // A seat from before the app was closed. Not if its bus has gone: nobody saw whether the rider got on.
    if (bookings.held(user.email) case final b?
        when b.status == BookingStatus.boarded || sim.arrival(b.route, b.bus, b.fromStop) >= sim.now) {
      followSeat();
    }
  }

  /// The chosen place wins. Otherwise the phone, but only when it is in the city.
  LatLng? _startFrom(LatLng? at) => chosen.value?.at ?? (!demoHome.value && at != null && inCity(at) ? at : null);

  void startAt(Place? place) {
    planned.value = null;
    chosen.value = place;
    _moveStart(phone.value);
  }

  /// Asks RouteWatch for a way to a stop, or to any other place.
  void goTo(Place place, [int? arriveBy]) {
    if (place is Spot) agent.spots[place.name] = place;
    question.value = 'take me to ${Commute(place, arriveBy)}';
  }

  void movePhone(LatLng at) {
    _moveStart(at);
    phone.value = at;
  }

  /// Trips start somewhere else now. After 100 metres the walks are looked up again.
  void _moveStart(LatLng? phone) {
    final at = agent.from = _startFrom(phone);
    if (!mapTiles || at == null || (_walksFrom != null && metresBetween(at, _walksFrom!) < 100)) return;
    _walksFrom = at;
    agent.walks = const {};
    findWalks(at).then((walks) {
      if (_walksFrom == at) agent.walks = walks;
    });
  }

  void turnPhone(double radians) => heading.value = radians;

  void useDemoHome(bool value) {
    planned.value = null;
    chosen.value = null;
    demoHome.value = value;
    _moveStart(phone.value);
  }

  /// The trip the map draws.
  TripOption? get shown => planned.value ?? trip.option;

  /// Where trips start from.
  LatLng get start => agent.from ?? (planned.value == null ? trip.changedAt : null) ?? home;

  /// Where the rider is. Without a usable phone position, a demo rider walks
  /// to the stop and rides along with the trip.
  LatLng get you {
    if (agent.from case final at?) return at;
    final o = trip.option;
    if (o == null) return home;
    final walked = o.walk == 0 ? 1.0 : ((sim.now - o.leave) / o.walk).clamp(0.0, 1.0);
    final start = trip.changedAt ?? home;
    return switch (trip.state) {
      Planned() => start,
      Waiting() => LatLng(
        start.latitude + (o.from.at.latitude - start.latitude) * walked,
        start.longitude + (o.from.at.longitude - start.longitude) * walked,
      ),
      Onboard() => sim.position(o.route, o.bus) ?? o.from.at,
      _ => o.to.at,
    };
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  loadPlaces(await rootBundle.loadString('assets/places.json'));
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final app = AppModel(db: await AppDatabase.open(sample: sampleData));
  app.sim.start();
  await startSampleDay(app);
  app.online.start();
  ChatLlm.warmUp();
  runApp(RouteWatchApp(app));

  // Only riders are asked for their location, and only after signing in.
  var following = false;
  void follow() {
    if (following || app.accounts.current?.role != Role.rider) return;
    following = true;
    followPhone(app);
  }

  app.accounts.addListener(follow);
  follow();
}

class RouteWatchApp extends StatelessWidget {
  final AppModel app;
  const RouteWatchApp(this.app, {super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.accounts,
    builder: (context, _) {
      final user = app.accounts.current;
      return MaterialApp(
        // A new key per user throws away the last user's screens.
        key: ValueKey(user?.email),
        title: 'RouteWatch',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: user == null ? AuthScreen(app) : HomeScreen(app, role: user.role),
      );
    },
  );
}

class HomeScreen extends StatefulWidget {
  final AppModel app;
  final Role role; // each kind of user has their own tabs
  const HomeScreen(this.app, {super.key, required this.role});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  String? lastPrompt;
  Booking? lastBooking;

  void open(int index) => setState(() => tab = index);

  @override
  void initState() {
    super.initState();
    widget.app.trip.addListener(remind);
    widget.app.bookings.addListener(announce);
  }

  @override
  void dispose() {
    widget.app.trip.removeListener(remind);
    widget.app.bookings.removeListener(announce);
    super.dispose();
  }

  /// Tells the rider when to leave, get on and get off, whichever screen is open.
  void remind() {
    final prompt = widget.app.trip.prompt;
    if (prompt == lastPrompt || !mounted) return;
    lastPrompt = prompt;
    if (prompt == null) return;
    _say(prompt);
  }

  /// Tells an operator that somebody has booked seats on another phone.
  void announce() {
    final booking = widget.app.bookings.newest;
    if (booking == null || booking == lastBooking || !mounted) return;
    lastBooking = booking;
    if (booking.route.owner == widget.app.accounts.current?.email) {
      _say('New booking: ${booking.riderName}, ${booking.seatsText} from ${booking.from}.');
    }
  }

  void _say(String text) {
    HapticFeedback.vibrate();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  List<(IconData, String, Widget)> _tabs(AppModel app) => switch (widget.role) {
    Role.rider => [
      (Icons.map_outlined, 'Map', MapScreen(app, onAsk: () => open(1))),
      (Icons.smart_toy_outlined, 'Ask', AskScreen(app, onTripStarted: () => open(2), onShowMap: () => open(0))),
      (Icons.directions_bus_outlined, 'My trip', TripScreen(app, onAsk: () => open(1))),
      (
        Icons.person_outline,
        'Profile',
        ProfileScreen(
          app,
          onPlan: (commute) {
            open(1);
            app.goTo(commute.place, commute.arriveBy == null || commute.arriveBy! < app.sim.now ? null : commute.arriveBy);
          },
        ),
      ),
    ],
    Role.staff => [
      (Icons.confirmation_number_outlined, 'Bookings', OperatorBookings(app, onRoutes: () => open(1))),
      (Icons.route_outlined, 'My routes', OperatorRoutes(app)),
      (Icons.person_outline, 'Profile', ProfileScreen(app)),
    ],
    Role.conductor => [
      (Icons.event_seat_outlined, 'Seats', ConductorScreen(app)),
      (Icons.person_outline, 'Profile', ProfileScreen(app)),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final app = widget.app, tabs = _tabs(app);
    // The back button returns to the first tab before it leaves the app.
    return PopScope(
      canPop: tab == 0,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) open(0);
      },
      child: Scaffold(
        // The ticker mode tells a hidden map that it need not follow the buses.
        body: IndexedStack(index: tab, children: [
          for (final (i, (_, _, screen)) in tabs.indexed) TickerMode(enabled: i == tab, child: screen),
        ]),
        bottomNavigationBar: ListenableBuilder(
          listenable: app.trip,
          builder: (context, _) => BottomBar(
            tabs: [for (final (icon, label, _) in tabs) (icon, label)],
            selected: tab,
            alert: app.trip.warning != null ? 'My trip' : null,
            onSelected: (index) {
              FocusManager.instance.primaryFocus?.unfocus();
              open(index);
            },
          ),
        ),
      ),
    );
  }
}
