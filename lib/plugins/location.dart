// The light edition (tool/make_lite.sh) swaps this file for
// lite/lib/plugins/location.dart, which has no location library.
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../mishwar/geo.dart';

/// The phone's location now, or null (no permission, GPS off, too slow).
Future<LatLng?> currentLocation() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) return null;
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
    );
    return LatLng(pos.latitude, pos.longitude);
  } catch (e) {
    debugPrint('location failed: $e');
    try {
      final last = await Geolocator.getLastKnownPosition();
      return last == null ? null : LatLng(last.latitude, last.longitude);
    } catch (_) {
      return null;
    }
  }
}
