package com.tempting.mornyeenhancer

import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.content.Intent
import android.os.Process
import android.util.Log
import android.view.Gravity
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.TextView
import io.github.libxposed.api.XposedInterface
import io.github.libxposed.api.XposedModule
import io.github.libxposed.api.XposedModuleInterface.PackageReadyParam

private const val TAG = "MornyeEnhancer"
private const val PREFS = "FlutterSharedPreferences"
private const val FULL_GLASS = "flutter.mornye_full_liquid_glass"

class ModuleMain : XposedModule() {

    override fun onPackageReady(param: PackageReadyParam) {
        if (!param.isFirstPackage || param.packageName != "com.zarz.mornye") return
        try {
            val onResume = Activity::class.java.getDeclaredMethod("onResume")
            onResume.isAccessible = true
            hook(onResume).intercept(XposedInterface.Hooker { chain ->
                val result = chain.proceed()
                try {
                    val activity = chain.thisObject as Activity
                    if (activity.javaClass.name.endsWith("MainActivity")) addButton(activity)
                } catch (t: Throwable) {
                    log(Log.ERROR, TAG, "Could not add button", t)
                }
                result
            })
        } catch (t: Throwable) {
            log(Log.ERROR, TAG, "Hook failed", t)
        }
    }

    // A native button floating over Flutter's canvas, on the right edge
    private fun addButton(activity: Activity) {
        val root = activity.findViewById<ViewGroup>(android.R.id.content)
        if (root.findViewWithTag<TextView>(TAG) != null) return
        val size = (40 * activity.resources.displayMetrics.density).toInt()
        val button = TextView(activity).apply {
            tag = TAG
            text = "✨"
            textSize = 18f
            gravity = Gravity.CENTER
            alpha = 0.7f
            contentDescription = TAG
            setOnClickListener { showOptions(activity) }
        }
        root.addView(
            button,
            FrameLayout.LayoutParams(size, size, Gravity.END or Gravity.CENTER_VERTICAL)
        )
    }

    private fun showOptions(activity: Activity) {
        val prefs = activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val checked = booleanArrayOf(prefs.getBoolean(FULL_GLASS, false))
        AlertDialog.Builder(activity, android.R.style.Theme_DeviceDefault_Dialog_Alert)
            .setTitle(TAG)
            .setMultiChoiceItems(arrayOf("Full Liquid Glass"), checked) { _, i, on ->
                checked[i] = on
            }
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Apply & restart") { _, _ ->
                prefs.edit().putBoolean(FULL_GLASS, checked[0]).commit()
                restart(activity)
            }
            .show()
    }

    // Mornye reads the setting at startup
    private fun restart(activity: Activity) {
        val launch = activity.packageManager.getLaunchIntentForPackage(activity.packageName)
            ?: return
        activity.startActivity(Intent.makeRestartActivityTask(launch.component))
        Process.killProcess(Process.myPid())
    }
}
