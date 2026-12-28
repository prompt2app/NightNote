package com.prompt2app.diary100

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

class UpdateFileProvider : FileProvider()

// 指纹解锁需要 FragmentActivity。
class MainActivity : FlutterFragmentActivity() {
    private var screenOff: BroadcastReceiver? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // 最近任务里不显示日记画面。
        if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(false)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 手机锁屏时通知界面上锁。在后台也能收到，只有系统能发这个广播。
        val screen = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nightnote/screen")
        screenOff = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) = screen.invokeMethod("off", null)
        }.also { registerReceiver(it, IntentFilter(Intent.ACTION_SCREEN_OFF)) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nightnote/update").setMethodCallHandler { call, result ->
            when (call.method) {
                "canInstall" ->
                    result.success(Build.VERSION.SDK_INT < 26 || packageManager.canRequestPackageInstalls())
                "openSettings" -> {
                    if (Build.VERSION.SDK_INT >= 26) {
                        startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                    }
                    result.success(null)
                }
                "install" -> {
                    val file = File(call.argument<String>("path")!!)
                    val uri = FileProvider.getUriForFile(this, "$packageName.update", file)
                    startActivity(
                        Intent(Intent.ACTION_VIEW)
                            .setDataAndType(uri, "application/vnd.android.package-archive")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    )
                    result.success(null)
                }
                "sha256" -> work(result) { ApkPatch.sha256(File(call.argument<String>("path")!!)) }
                "applyPatch" -> work(result) {
                    ApkPatch.apply(
                        File(applicationInfo.sourceDir),
                        File(call.argument<String>("patch")!!),
                        File(call.argument<String>("out")!!)
                    )
                }
                "openPage" -> {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.argument<String>("url")!!)))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nightnote/photo").setMethodCallHandler { call, result ->
            when (call.method) {
                "shrink" -> work(result) {
                    PhotoShrink.run(call.argument<String>("path")!!, call.argument<Int>("side")!!, call.argument<Int>("quality")!!)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        screenOff?.let { unregisterReceiver(it) }
        screenOff = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun work(result: MethodChannel.Result, job: () -> Any) = thread {
        val r = runCatching(job)
        runOnUiThread { r.fold({ result.success(it) }, { result.error("failed", it.message, null) }) }
    }
}
