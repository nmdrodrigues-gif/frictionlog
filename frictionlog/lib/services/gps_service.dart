import 'dart:async';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../db/database_helper.dart';
import '../models/gps_point.dart';

/// Manages continuous GPS tracking with a foreground service so recording
/// continues even when the screen is off.
///
/// Call [start] when the shift begins and [stop] when it ends.
/// The last known position is exposed via [lastPosition].
class GpsService {
  GpsService._();
  static final GpsService instance = GpsService._();

  int? _turnoId;
  StreamSubscription<Position>? _positionSub;
  Position? _lastPosition;
  bool _running = false;

  Position? get lastPosition => _lastPosition;
  bool get isRunning => _running;

  /// Initialises the foreground task configuration (call once at app start).
  static void initForegroundTask() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'frictionlog_gps',
        channelName: 'FrictionLog GPS',
        channelDescription: 'Registo GPS em background',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: true,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(5000),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  /// Requests location permissions. Returns true if granted.
  Future<bool> requestPermissions() async {
    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.deniedForever) return false;
    return perm == LocationPermission.always ||
        perm == LocationPermission.whileInUse;
  }

  /// Starts GPS recording for [turnoId].
  Future<void> start(int turnoId) async {
    if (_running) return;
    _turnoId = turnoId;
    _running = true;

    // Start the foreground service to keep us alive in background.
    await FlutterForegroundTask.startService(
      notificationTitle: 'FrictionLog',
      notificationText: 'GPS activo – turno em curso',
    );

    const settings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10, // metres between updates
    );

    _positionSub = Geolocator.getPositionStream(locationSettings: settings)
        .listen(_onPosition);
  }

  void _onPosition(Position pos) {
    _lastPosition = pos;
    if (_turnoId == null) return;
    final point = GpsPoint(
      turnoId: _turnoId!,
      timestamp: pos.timestamp,
      latitude: pos.latitude,
      longitude: pos.longitude,
      precisao: pos.accuracy,
      altitude: pos.altitude,
      velocidade: pos.speed,
    );
    DatabaseHelper.instance.insertGpsPoint(point);
  }

  /// Stops GPS recording and the foreground service.
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    await _positionSub?.cancel();
    _positionSub = null;
    await FlutterForegroundTask.stopService();
    _turnoId = null;
  }

  // ─── Distance helpers ─────────────────────────────────────────────────────

  /// Haversine distance in metres between two lat/lon pairs.
  static double haversine(
      double lat1, double lon1, double lat2, double lon2) {
    const r = 6371000.0;
    final dLat = _deg2rad(lat2 - lat1);
    final dLon = _deg2rad(lon2 - lon1);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(_deg2rad(lat1)) *
            math.cos(_deg2rad(lat2)) *
            math.pow(math.sin(dLon / 2), 2);
    return r * 2 * math.asin(math.sqrt(a));
  }

  static double _deg2rad(double d) => d * math.pi / 180;

  /// Total distance (km) from a list of GPS points.
  static double totalDistanceKm(List<GpsPoint> points) {
    double total = 0;
    for (int i = 1; i < points.length; i++) {
      total += haversine(
        points[i - 1].latitude,
        points[i - 1].longitude,
        points[i].latitude,
        points[i].longitude,
      );
    }
    return total / 1000;
  }
}
