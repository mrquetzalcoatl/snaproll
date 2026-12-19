import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'api_client.dart';

enum LocationAccess { granted, serviceDisabled, denied, deniedForever }

class LocationService {
  LocationService(this._api);

  final ApiClient _api;

  Future<LocationAccess> ensurePermission({bool request = true}) async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return LocationAccess.serviceDisabled;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && request) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        return LocationAccess.deniedForever;
      }
      if (permission == LocationPermission.denied) {
        return LocationAccess.denied;
      }
      return LocationAccess.granted;
    } catch (e) {
      debugPrint('[location] permission error: $e');
      return LocationAccess.denied;
    }
  }

  Future<bool> sendCurrentLocation({bool requestPermission = false}) async {
    try {
      final access = await ensurePermission(request: requestPermission);
      if (access != LocationAccess.granted) return false;

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );

      await _api.postJson('location_ping', {
        'latitude': position.latitude,
        'longitude': position.longitude,
        'accuracy': position.accuracy,
      });
      return true;
    } on ApiException catch (e) {
      debugPrint('[location] api: ${e.message}');
      return false;
    } catch (e) {
      debugPrint('[location] send error: $e');
      return false;
    }
  }

  Future<bool> openAppSettings() => Geolocator.openAppSettings();
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();
}
