import 'package:flutter/material.dart';

import '../data.dart';
import '../main.dart';
import '../places.dart';
import '../theme.dart';
import '../widgets.dart';

/// Lets somebody pick any place in the city, or with [stopsOnly] a stop. Returns null if they pick nothing.
Future<Place?> pickPlace(BuildContext context, AppModel app, {String title = 'Where to?', bool stopsOnly = false}) =>
    showSheet<Place>(context, (_) => _PlacePicker(app, title, stopsOnly));

class _PlacePicker extends StatefulWidget {
  final AppModel app;
  final String title;
  final bool stopsOnly;
  const _PlacePicker(this.app, this.title, this.stopsOnly);

  @override
  State<_PlacePicker> createState() => _PlacePickerState();
}

class _PlacePickerState extends State<_PlacePicker> {
  String search = '';
  bool searching = false;
  List<Spot>? online; // what the internet knows, once it was asked

  /// Only when somebody asks for it: the free search service does not allow a search for every letter.
  Future<void> _searchOnline() async {
    if (search.trim().isEmpty || searching || widget.stopsOnly || !widget.app.mapTiles) return;
    final words = search;
    setState(() => searching = true);
    final found = await searchCity(words);
    if (!mounted) return;
    setState(() {
      searching = false;
      if (words == search) online = found ?? const [];
    });
  }

  @override
  Widget build(BuildContext context) {
    final near = widget.app.start;
    var found = search.trim().isEmpty ? allStops.toList() : searchPlaces(search, near: near);
    if (widget.stopsOnly) found = found.whereType<Stop>().toList();
    final all = [...?online, ...found];
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: widget.title,
                fillColor: canvas,
                prefixIcon: const Icon(Icons.search),
              ),
              onSubmitted: (_) => _searchOnline(),
              onChanged: (text) => setState(() {
                search = text;
                online = null;
              }),
            ),
            if (searching) const LinearProgressIndicator(),
            Expanded(
              child: ListView(
                children: [
                  for (final place in all)
                    ListTile(
                      leading: Icon(place is Stop ? Icons.directions_bus_outlined : Icons.place_outlined, color: ink),
                      title: Text(place.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(place is Stop ? 'Stop' : place.address, style: const TextStyle(color: muted)),
                      onTap: () => Navigator.pop(context, place),
                    ),
                  if (online == null && search.trim().isNotEmpty && !widget.stopsOnly)
                    ListTile(
                      leading: const Icon(Icons.travel_explore, color: ink),
                      title: Text('Search online for "${search.trim()}"'),
                      onTap: _searchOnline,
                    )
                  else if (all.isEmpty)
                    const Padding(padding: EdgeInsets.all(16), child: Text('Nothing found. Try another name.')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
