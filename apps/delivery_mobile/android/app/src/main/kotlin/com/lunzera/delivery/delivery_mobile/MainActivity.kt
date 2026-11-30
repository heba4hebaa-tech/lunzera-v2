package com.lunzera.delivery.delivery_mobile

import android.content.ComponentName
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channel = "lunzera/launcher_icon"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channel).setMethodCallHandler { call, result ->
            if (call.method == "setIcon") {
                val key = call.argument<String>("key") ?: "default"
                val names = mapOf(
                    "default" to "IconDefault",
                    "gold" to "IconGold",
                    "green" to "IconGreen",
                    "pink" to "IconPink",
                    "brand" to "IconBrand"
                )
                val selected = names[key] ?: "IconDefault"
                for ((k, n) in names) {
                    val state = if (k == key) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                                else PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                    packageManager.setComponentEnabledSetting(
                        ComponentName(this, "$packageName.$n"),
                        state,
                        PackageManager.DONT_KILL_APP
                    )
                }
                result.success(selected)
            } else {
                result.notImplemented()
            }
        }
    }
}
