package com.prompt2app.diary100

import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity

// 指纹解锁需要 FragmentActivity。
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // 最近任务里不显示日记画面。
        if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(false)
    }
}
