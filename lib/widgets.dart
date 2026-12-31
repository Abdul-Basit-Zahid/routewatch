// Small pieces that several screens share.
import 'package:flutter/material.dart';
import 'theme.dart';

/// Your own picture from assets/images if it is there, otherwise [fallback].
/// See GEMINI_PROMPTS.md for the file names.
class Art extends StatelessWidget {
  final String file;
  final Widget fallback;
  final double? size;
  const Art(this.file, {super.key, required this.fallback, this.size});

  @override
  Widget build(BuildContext context) => Image.asset('assets/images/$file',
      width: size, height: size, fit: BoxFit.contain, filterQuality: FilterQuality.high, errorBuilder: (_, _, _) => fallback);
}

/// The app's mark: a bus in a yellow rounded square.
class Logo extends StatelessWidget {
  final double size;
  const Logo({super.key, this.size = 72});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: yellow, borderRadius: BorderRadius.circular(size * 0.32)),
        child: Icon(Icons.directions_bus_rounded, color: ink, size: size * 0.58),
      );
}

/// A panel that slides up from the bottom, clear of the phone's own buttons.
Future<T?> showSheet<T>(BuildContext context, WidgetBuilder builder, {double maxHeight = 0.8}) => showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      barrierColor: Colors.black26,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * maxHeight),
      builder: (sheet) => SafeArea(top: false, child: builder(sheet)),
    );

/// A card with a heading.
class Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const Section(this.title, {super.key, required this.children});

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            ...children,
          ]),
        ),
      );
}

/// The tabs, fixed to the bottom of the screen.
class BottomBar extends StatelessWidget {
  final List<(IconData, String)> tabs;
  final int selected;
  final ValueChanged<int> onSelected;
  final String? alert; // the tab that shows a red dot
  const BottomBar({super.key, required this.tabs, required this.selected, required this.onSelected, this.alert});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: line))),
        child: NavigationBar(
          selectedIndex: selected,
          onDestinationSelected: onSelected,
          destinations: [
            for (final (icon, label) in tabs)
              NavigationDestination(
                  icon: Badge(isLabelVisible: label == alert, smallSize: 9, child: Icon(icon)), label: label),
          ],
        ),
      );
}

/// A friendly message for a screen with nothing on it yet.
class EmptyState extends StatelessWidget {
  final Widget picture;
  final String title, message;
  final Widget? action;
  const EmptyState(this.picture, this.title, this.message, {super.key, this.action});

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            picture,
            const SizedBox(height: 16),
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700), textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(message, style: const TextStyle(color: muted), textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ]),
        ),
      );
}
