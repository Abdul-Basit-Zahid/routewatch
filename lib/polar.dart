// Payments through Polar (polar.sh), in its sandbox only: wallet money and Premium.
// The app and the booking server both ask Polar itself whether a payment went through.
import 'dart:convert';
import 'package:http/http.dart' as http;

/// What Polar says about one payment.
typedef Payment = ({int rupees, String status});

class Polar {
  /// The two checkout links from your Polar sandbox dashboard, in polar.sandbox.json.
  final String wallet, premium;
  final http.Client? client; // tests use a pretend Polar

  const Polar({
    this.wallet = const String.fromEnvironment('POLAR_WALLET'),
    this.premium = const String.fromEnvironment('POLAR_PREMIUM'),
    this.client,
  });

  /// Only sandbox links are accepted, so no real money can move.
  static bool _isTest(String link) => RegExp(r'^https://sandbox[a-z-]*\.polar\.sh/').hasMatch(link);

  bool get sellsPremium => _isTest(premium);
  bool get takesMoney => _isTest(wallet);

  /// The page to pay on: for wallet money if [rupees] is given, else for Premium.
  Uri checkout(String email, {int? rupees}) => Uri.parse(rupees == null ? premium : wallet).replace(queryParameters: {
        if (rupees != null) 'amount': '${rupees * 100}', // in paisa
        // The demo accounts have made-up addresses.
        if (!email.endsWith('.demo')) 'customer_email': email,
        'theme': 'light',
      });

  /// The number of the payment, which is in the address of its page.
  static String? idIn(String address) => RegExp(r'polar_c_\w+').stringMatch(address);

  /// Asks Polar about a payment. Null if there is no such payment in rupees, or no connection.
  Future<Payment?> find(String id) async {
    if (idIn(id) != id) return null;
    try {
      final url = Uri.https('sandbox-api.polar.sh', '/v1/checkouts/client/$id');
      final reply = await (client?.get(url) ?? http.get(url)).timeout(const Duration(seconds: 10));
      final Map<String, dynamic> payment = jsonDecode(reply.body);
      if (reply.statusCode != 200 || payment['currency'] != 'pkr') return null;
      return (rupees: (payment['amount'] as int) ~/ 100, status: payment['status'] as String);
    } catch (_) {
      return null;
    }
  }
}
