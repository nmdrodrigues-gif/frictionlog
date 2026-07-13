import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'db/database_helper.dart';
import 'models/turno.dart';
import 'screens/main_screen.dart';
import 'screens/shift_start_screen.dart';
import 'services/gps_service.dart';

/// Entry point.
/// On cold start: if there is an open shift in the DB (app was killed mid-shift),
/// we resume it directly on the MainScreen so no data is lost.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialise background foreground-service configuration.
  GpsService.initForegroundTask();

  // Check for an open (not yet finished) shift.
  final Turno? openTurno = await DatabaseHelper.instance.getOpenTurno();

  // If there was an open shift resume GPS recording.
  if (openTurno != null) {
    final gpsOk = await GpsService.instance.requestPermissions();
    if (gpsOk) {
      await GpsService.instance.start(openTurno.id!);
    }
  }

  runApp(FrictionLogApp(resumeTurno: openTurno));
}

class FrictionLogApp extends StatelessWidget {
  final Turno? resumeTurno;

  const FrictionLogApp({super.key, this.resumeTurno});

  @override
  Widget build(BuildContext context) {
    return WithForegroundTask(
      child: MaterialApp(
        title: 'FrictionLog',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          colorScheme: const ColorScheme.dark(
            primary: Color(0xFF1565C0),
            surface: Color(0xFF121212),
          ),
          scaffoldBackgroundColor: const Color(0xFF121212),
        ),
        home: resumeTurno != null
            ? MainScreen(turno: resumeTurno!)
            : const ShiftStartScreen(),
      ),
    );
  }
}
