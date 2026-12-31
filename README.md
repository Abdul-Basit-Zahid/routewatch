# RouteWatch

Live buses and vans of Islamabad on a 3D map, trips to any place, seat booking, and an AI trip agent.
Built in Flutter for Android.
CSE325 Software Construction and Development. Abdul Basit Zahid (FA23-BSE-003).


## Run it

Plug in the phone and run this. Leave out a `--dart-define-from-file` whose file you do not have; those two hold the AI key
and the test payment links, so they are not on GitHub.

```powershell
flutter run --release --dart-define-from-file=polar.sandbox.json --dart-define-from-file=online.json
```

**The AI:** with a key in `online.json` it needs only internet. Without a key it uses a local model (once:
`ollama pull qwen2.5-coder:1.5b`).

**Sharing bookings between phones:** plug in the phone and double-click [tools/demo.cmd](tools/demo.cmd). It starts the
booking server on this computer (and the local model) and lets the phone reach them. The app also works without it.

**Without a cable:** see [docs/ONLINE_SETUP.md](docs/ONLINE_SETUP.md). Keep `online.json` private.

## Three kinds of account

| Account | Tabs | What they do |
|---|---|---|
| Rider | Map, Ask, My trip, Profile | find a bus or van to any place, book, pay, and be guided |
| Operator | Bookings, My routes, Profile | make routes, and see which seats are booked, between which stops and for how long |
| Conductor | Seats, Profile | register a vehicle, watch its seat plan, and tap a free seat for a cash passenger |

The sign-in screen has a demo button for each. Passwords are stored only as salted hashes, and five wrong tries
block sign-in for 30 seconds.

## Demo (about three minutes)

1. **Demo operator**: Bookings shows the seats booked on each bus. In **My routes**, tap **Make a route**, add stops by
   typing ("I8") or tapping the map, give it a name and save. It is on the road at once.
2. **Demo rider**: tap a bus on the map to see its stops and book a seat.
3. **Ask** > "Get me to university". The agent asks **which** university. Tap one, then **Start trip**.
4. **Profile > Demo tools**: delay the line. **My trip** warns you and offers another bus. The booked seat moves too.

## How it works

**Places.** [assets/places.json](assets/places.json) holds 5,890 real places from OpenStreetMap, so typing "I8" finds I-8 without
internet. What is not in it is looked up online. The search is in [lib/places.dart](lib/places.dart).

**The agent** ([lib/agent.dart](lib/agent.dart), [lib/trip_agent.dart](lib/trip_agent.dart)):

1. It reads the place, the deadline and the wishes ("cheapest", "by van") from the text.
2. No place named? The AI model works out *why* the rider is travelling ("I am starving" is eating), and the agent asks
   which place. It never picks one itself.
3. The model calls the tool `findRoutes`, sees the buses and picks one.
4. A safety check compares the pick with the timetable and replaces a poor one.

The model is the online one that `online.json` names (DeepSeek, `deepseek-flash`) when it has a key, otherwise
`qwen2.5-coder:1.5b` on this computer. If the model cannot be reached, simple rules plan the trip. The small line under an answer says which one it was.

**Time.** The app runs on the real time in Islamabad. A day of the timetable goes from 5:00 to 5:00.

**Trips.** `findOptions` ([lib/planner.dart](lib/planner.dart)) finds rides, with changes if needed
([lib/changes.dart](lib/changes.dart)). During a trip, `TripController` ([lib/trip.dart](lib/trip.dart)) watches the bus and looks for a
better one if it runs late.

**Booking and money.** A rider holds one trip at a time. Booking puts the fare aside in the wallet. When the rider is on board, the fare goes to the operator.
On arrival the booking ends by itself. Whoever never got on keeps the money. The server gives out seats one request at a time, so
the last one cannot be sold twice.

**Payments.** Money reaches the wallet only through a Polar checkout ([lib/polar.dart](lib/polar.dart)). The app asks Polar whether the
payment went through, and the booking server asks again itself instead of believing the phone. Every payment is kept with its
number, amount, time and status. One that was left or failed adds nothing.

**Map.** One 23 MB file in the app: streets from OpenStreetMap, building outlines from Overture Maps
([how it was made](tools/city_map/README.md)). Most building heights are estimates.

## The code

| File | What it does |
|---|---|
| `lib/main.dart` | The app, its shared state and the tabs |
| `lib/data.dart` | Stops, routes, times and fares |
| `lib/simulator.dart` | The clock, and where every bus is |
| `lib/route_book.dart` | The routes that operators make |
| `lib/planner.dart`, `lib/changes.dart` | Find trips and choose one |
| `lib/places.dart` | Finds any place in the city |
| `lib/agent.dart`, `lib/trip_agent.dart` | The AI agent |
| `lib/trip.dart` | The current trip |
| `lib/bookings.dart`, `lib/wallet.dart` | Seats and money |
| `lib/accounts.dart`, `lib/database.dart` | Sign-in, and the 8 SQLite tables |
| `lib/online.dart`, `server/` | Sharing between phones |
| `lib/walking.dart`, `lib/location.dart`, `lib/street_path.dart` | Walking directions, GPS, positions along a road |
| `lib/polar.dart` | Payments |
| `lib/sample_data.dart`, `lib/roads.dart` | Sample data, and the real roads of the built-in lines |
| `lib/screens/` | The screens (the conductor's is `conductor_screen.dart`) |

| Pattern | Where |
|---|---|
| Observer | `Simulator`, `Accounts`, `Bookings`, `RouteBook` and `Online` notify the screens |
| Strategy | `RouteStrategy`: `Fastest`, `LeastWalking`, `LeastCrowded`, `Cheapest` |
| State | `TripState`: `Planned`, `Waiting`, `Onboard`, `Arrived` |
| Command | `AgentTool`: the agent can only do what is listed |

## Tests

```powershell
flutter test
```

`test/unit`, `test/integration`, `test/screens` and `test/quality` (responsiveness, reliability, security, performance). The system test in
`integration_test/` runs on a device, and replaces an installed RouteWatch and its data. Results are in the test report.

## Honest limits

- The 12 built-in lines, their times, fares and crowding are sample data. Stops, roads and places are real. Buses move by
  the timetable, not by GPS.
- The night buses are only there so that the sample timetable is never empty.
- The booking server is not on the internet yet, and each account belongs to one phone.
- Payments use Polar's sandbox (card `4242 4242 4242 4242`, any future date, any code). Never enter a real card.
- [Polar's rules](https://polar.sh/legal/acceptable-use-policy) exclude travel services and balances for customers. A real launch would
  need another company for the fares, such as JazzCash or Easypaisa. Only `lib/polar.dart` and the checkout screen would change.
- The AI key is packed into the app, so somebody determined could take it out. A real product would keep it on the server.
- Online place search, walking paths and the roads of new routes use free public OpenStreetMap servers, which get the points or
  words they need. Without internet the app draws straight lines.
- Alerts appear only while the app is open.

Pictures were made with Google Gemini ([prompts](GEMINI_PROMPTS.md)).
