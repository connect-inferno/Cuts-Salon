import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/salon_plan.dart';
import 'login_directory.dart';

String _key(String salonId) => 'stylux.plan.$salonId';

/// The salon's plan, from `salonPlans/{salonId}` in the shared salon-saas
/// project: the operator dashboard signs in there, so it can write it, and no
/// salon can. One read per load. When it can't be read, the plan this device
/// saw last, else Full - an outage must never lock a salon out.
Future<SalonPlan> loadSalonPlan(String salonId) async {
  try {
    final app = await directoryApp().timeout(const Duration(seconds: 5));
    final doc = await FirebaseFirestore.instanceFor(app: app)
        .collection('salonPlans')
        .doc(salonId)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 5));
    final data = doc.data();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(salonId), jsonEncode({for (final k in ['plan', 'extras', 'paidUntil']) k: data?[k]}));
    } catch (_) {} // no storage (private window)
    return SalonPlan.fromDoc(data);
  } catch (e) {
    debugPrint('[Stylux] could not read the plan, using the last one: $e');
    return lastSeenPlan(salonId);
  }
}

/// The plan this device saw last; Full if it never has.
Future<SalonPlan> lastSeenPlan(String salonId) async {
  try {
    final saved = (await SharedPreferences.getInstance()).getString(_key(salonId));
    return SalonPlan.fromDoc(saved == null ? null : jsonDecode(saved) as Map<String, dynamic>);
  } catch (_) {
    return SalonPlan.full;
  }
}
