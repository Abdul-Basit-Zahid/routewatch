import 'dart:async';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../main.dart';
import '../polar.dart';
import '../theme.dart';
import '../wallet.dart';

/// Shows a web page and tells which address it is at.
typedef CheckoutView = Widget Function(Uri page, void Function(String address) onAddress);

Widget checkoutWebView(Uri page, void Function(String) onAddress) => _Web(page, onAddress);

class _Web extends StatefulWidget {
  final Uri page;
  final void Function(String) onAddress;
  const _Web(this.page, this.onAddress);

  @override
  State<_Web> createState() => _WebState();
}

class _WebState extends State<_Web> {
  bool offline = false;
  late final web = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(NavigationDelegate(
      onUrlChange: (change) => widget.onAddress(change.url ?? ''),
      onWebResourceError: (e) {
        if (mounted && (e.isForMainFrame ?? false)) setState(() => offline = true);
      },
    ))
    ..loadRequest(widget.page);

  @override
  Widget build(BuildContext context) => offline
      ? const Center(child: Text('Could not reach Polar. Check the internet connection.', style: TextStyle(color: bad)))
      : WebViewWidget(controller: web);
}

/// Opens Polar's checkout: for Premium, or to put [rupees] into the wallet.
Future<void> openCheckout(BuildContext context, AppModel app, {int? rupees}) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CheckoutScreen(app, rupees)));

class CheckoutScreen extends StatefulWidget {
  final AppModel app;
  final int? rupees;
  const CheckoutScreen(this.app, this.rupees, {super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  late final app = widget.app;
  late final email = app.accounts.current!.email;
  late final page = app.polar.checkout(email, rupees: widget.rupees);
  bool get forWallet => widget.rupees != null;
  String? payment; // its number, once Polar has opened the checkout
  Timer? timer;

  void onAddress(String address) {
    payment ??= Polar.idIn(address);
    if (payment != null) timer ??= Timer.periodic(const Duration(seconds: 2), (_) => _check());
  }

  /// Asks Polar whether the payment went through.
  Future<void> _check() async {
    final paid = forWallet
        ? await app.bookings.wallet.check(app.polar, email, payment!) == PaymentStatus.paid
        : (await app.polar.find(payment!))?.status == 'succeeded';
    if (!paid || !mounted || !timer!.isActive) return;
    timer!.cancel();
    if (!forWallet) app.accounts.update((u) => u.premium = true);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(forWallet ? 'Payment received.' : 'Premium is on.')));
    Navigator.pop(context);
  }

  @override
  void dispose() {
    // Left before paying: that cancels it.
    if (timer?.isActive ?? false) {
      timer!.cancel();
      if (forWallet) app.bookings.wallet.check(app.polar, email, payment!, left: true);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(forWallet ? 'Add Rs ${widget.rupees} (test mode)' : 'Premium (test mode)')),
        body: app.checkout(page, onAddress),
      );
}
