package com.rachaelstimeclock.rachaels_timeclock

import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "rachaels_timeclock/clock").setMethodCallHandler { call, result ->
            if (call.method == "boot") {
                val bootCount = Settings.Global.getInt(contentResolver, Settings.Global.BOOT_COUNT, -1)
                result.success(mapOf(
                    "count" to bootCount.takeIf { it >= 0 },
                    "elapsed" to SystemClock.elapsedRealtime()
                ))
            } else {
                result.notImplemented()
            }
        }
    }
}
