import 'package:flutter/material.dart';

import '../accounts.dart';
import '../bookings.dart';
import '../data.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets.dart';
import 'checkout_screen.dart';
import 'demo_tools.dart';
import 'place_picker.dart';
import 'wallet_parts.dart';

/// The account. Riders also have a wallet, bookings, a home stop, saved commutes and Premium.
class ProfileScreen extends StatelessWidget {
  final AppModel app;
  final void Function(Commute)? onPlan; // riders only
  const ProfileScreen(this.app, {super.key, this.onPlan});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([app.accounts, app.bookings, app.sim]),
    builder: (context, _) {
      final user = app.accounts.current;
      if (user == null) return const SizedBox();
      final myBookings = user.role == Role.rider ? app.bookings.forRider(user.email) : const <Booking>[];
      return Scaffold(
        appBar: AppBar(title: const Text('Profile')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  leading: CircleAvatar(
                    backgroundColor: yellow,
                    foregroundColor: ink,
                    child: Text(user.name.characters.first.toUpperCase()),
                  ),
                  title: Text(user.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(user.email),
                ),
              ),
              if (user.role == Role.rider) ...[
                WalletCard(app, user),
                if (myBookings.isNotEmpty)
                  Section('My bookings', children: [for (final b in myBookings.take(3)) _bookingItem(b)]),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.home_outlined, color: ink),
                        title: const Text('Home'),
                        subtitle: Text(user.homeStop == '' ? 'Not set' : user.homeStop),
                        onTap: () => _chooseHome(context),
                      ),
                      for (final commute in user.commutes)
                        ListTile(
                          leading: const Icon(Icons.bookmark_outline, color: ink),
                          title: Text('$commute'),
                          onTap: () => onPlan?.call(commute),
                          trailing: IconButton(
                            tooltip: 'Remove',
                            icon: const Icon(Icons.close),
                            onPressed: () => app.accounts.update((u) => u.commutes.remove(commute)),
                          ),
                        ),
                      _premium(context, user),
                    ],
                  ),
                ),
              ],
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.tune, color: ink),
                      title: const Text('Demo tools'),
                      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DemoTools(app))),
                    ),
                    ListTile(
                      leading: const Icon(Icons.logout, color: ink),
                      title: const Text('Sign out'),
                      onTap: app.accounts.signOut,
                    ),
                    ListTile(
                      leading: const Icon(Icons.delete_outline, color: bad),
                      title: const Text('Delete account', style: TextStyle(color: bad)),
                      onTap: () => _confirmDelete(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Future<void> _chooseHome(BuildContext context) async {
    final stop = await pickPlace(context, app, title: 'Your home stop', stopsOnly: true);
    if (stop != null) await app.accounts.update((u) => u.homeStop = stop.name);
  }

  Widget _bookingItem(Booking b) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text('${b.from} → ${b.to}', style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text('${b.route.label} · ${b.day.isEmpty || b.day == app.sim.day ? '' : '${b.day} '}${clock(b.boardTime)} · ${b.seatsText} · Rs ${b.totalFare}'),
    trailing: app.bookings.canCancel(b)
        ? TextButton(
            onPressed: () => app.bookings.cancel(b),
            style: TextButton.styleFrom(foregroundColor: bad),
            child: const Text('Cancel'),
          )
        : Text(b.status.label, style: TextStyle(color: b.active ? good : muted)),
  );

  Widget _premium(BuildContext context, Account user) => ListTile(
    leading: const Icon(Icons.auto_awesome_outlined, color: ink),
    title: const Text('Premium'),
    subtitle: Text(
      user.premium
          ? 'On. Autopilot can switch buses for you.'
          : app.polar.sellsPremium
          ? 'Autopilot switches buses for you. Test mode.'
          : 'Free until payments are set up.',
    ),
    trailing: user.premium
        ? TextButton(
            onPressed: () => app.accounts.update((u) => u.premium = false),
            child: const Text('Turn off'),
          )
        : app.polar.sellsPremium
        ? TextButton(onPressed: () => openCheckout(context, app), child: const Text('Subscribe'))
        : null,
  );

  Future<void> _confirmDelete(BuildContext context) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete this account?'),
        content: const Text('Everything saved for this account is removed from this phone. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            style: TextButton.styleFrom(foregroundColor: bad),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await app.deleteAccount();
  }
}
