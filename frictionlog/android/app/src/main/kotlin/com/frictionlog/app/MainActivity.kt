package com.frictionlog.app

import com.pravera.flutter_foreground_task.FlutterForegroundTaskPlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Register the FlutterForegroundTask plugin so it can be
        // managed from the main isolate.
        FlutterForegroundTaskPlugin.registerWith(
            flutterEngine.dartExecutor.binaryMessenger
        )
    }
}
