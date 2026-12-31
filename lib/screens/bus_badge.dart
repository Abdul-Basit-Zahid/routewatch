import 'package:flutter/material.dart';
import '../data.dart';
import '../theme.dart';

/// A bus (round) or a van (square) in the colour of its route.
class BusBadge extends StatelessWidget {
  final BusRoute route;
  const BusBadge(this.route, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: route.color,
          borderRadius: BorderRadius.circular(route.van ? 9 : 40),
          border: Border.all(color: Colors.white, width: 2),
        ),
        child: Icon(route.icon, color: Colors.white, size: 17),
      );
}
