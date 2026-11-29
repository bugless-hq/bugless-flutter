package dev.zerobugs.flutter;

import android.app.Activity;
import android.app.Application;
import android.content.Context;
import android.content.SharedPreferences;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.os.Build;
import android.os.Bundle;
import android.view.ViewTreeObserver;

import java.util.HashMap;
import java.util.Map;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** Android bridge for foreground ZeroBugs trigger events and settings. */
public final class ZeroBugsTriggerPlugin implements FlutterPlugin, ActivityAware,
        MethodChannel.MethodCallHandler, Application.ActivityLifecycleCallbacks {

    private MethodChannel channel;
    private SharedPreferences preferences;
    private SensorManager sensors;
    private Activity activity;
    private boolean resumed;
    private String mode;
    private Number revision;
    private boolean listeningEnabled;
    private int listenerId;
    private SensorEventListener shakeListener;
    private Runnable stopScreenshot;
    private final ViewTreeObserver.OnWindowFocusChangeListener windowFocus =
            focused -> refresh();

    /** Registers preferences and the native event channel. */
    @Override
    public void onAttachedToEngine(FlutterPluginBinding binding) {
        Context context = binding.getApplicationContext();
        preferences = context.getSharedPreferences("dev.zerobugs.feedback.triggers", Context.MODE_PRIVATE);
        sensors = (SensorManager) context.getSystemService(Context.SENSOR_SERVICE);
        channel = new MethodChannel(binding.getBinaryMessenger(), "dev.zerobugs/feedback_triggers");
        channel.setMethodCallHandler(this);
    }

    /** Removes native listeners and disconnects Flutter. */
    @Override
    public void onDetachedFromEngine(FlutterPluginBinding binding) {
        listeningEnabled = false;
        detachActivity();
        channel.setMethodCallHandler(null);
        channel = null;
    }

    /** Attaches the Flutter activity's foreground lifecycle. */
    @Override
    public void onAttachedToActivity(ActivityPluginBinding binding) {
        activity = binding.getActivity();
        resumed = activity.hasWindowFocus();
        activity.getApplication().registerActivityLifecycleCallbacks(this);
        activity.getWindow().getDecorView().getViewTreeObserver()
                .addOnWindowFocusChangeListener(windowFocus);
        refresh();
    }

    /** Detaches from the activity during a configuration change. */
    @Override
    public void onDetachedFromActivityForConfigChanges() { detachActivity(); }

    /** Attaches to the replacement activity after a configuration change. */
    @Override
    public void onReattachedToActivityForConfigChanges(ActivityPluginBinding binding) {
        onAttachedToActivity(binding);
    }

    /** Unregisters activity observation and listeners. */
    @Override
    public void onDetachedFromActivity() { detachActivity(); }

    private void detachActivity() {
        stopListeners();
        if (activity != null) {
            ViewTreeObserver observer = activity.getWindow().getDecorView().getViewTreeObserver();
            if (observer.isAlive()) observer.removeOnWindowFocusChangeListener(windowFocus);
            activity.getApplication().unregisterActivityLifecycleCallbacks(this);
        }
        activity = null;
        resumed = false;
    }

    /** Applies trigger configuration and persists user changes. */
    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        switch (call.method) {
            case "configure":
                mode = call.argument("mode");
                revision = call.argument("revision");
                boolean supported = supports(mode);
                boolean enabled = mode != null && preferences.getBoolean(mode, true);
                listeningEnabled = supported && enabled && Boolean.TRUE.equals(call.argument("foreground"));
                refresh();
                Map<String, Object> state = new HashMap<>();
                state.put("supported", supported);
                state.put("enabled", enabled);
                result.success(state);
                break;
            case "setEnabled":
                String selected = call.argument("mode");
                Boolean value = call.argument("enabled");
                if ((!"shake".equals(selected) && !"screenshot".equals(selected)) || value == null) {
                    result.error("invalid_trigger", null, null);
                    return;
                }
                boolean previous = preferences.getBoolean(selected, true);
                if (preferences.edit().putBoolean(selected, value).commit()) {
                    if (selected.equals(mode) && !value) {
                        listeningEnabled = false;
                        stopListeners();
                    }
                    result.success(null);
                } else {
                    preferences.edit().putBoolean(selected, previous).apply();
                    result.error("trigger_preference_write_failed", null, null);
                }
                break;
            case "stop":
                mode = null;
                listeningEnabled = false;
                stopListeners();
                result.success(null);
                break;
            default:
                result.notImplemented();
        }
    }

    private boolean supports(String selected) {
        if (activity == null) return false;
        if ("screenshot".equals(selected)) {
            return Build.VERSION.SDK_INT >= 34
                    && activity.checkSelfPermission("android.permission.DETECT_SCREEN_CAPTURE")
                       == android.content.pm.PackageManager.PERMISSION_GRANTED;
        }
        return "shake".equals(selected) && sensors != null
                && sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) != null;
    }

    private void refresh() {
        stopListeners();
        if (!listeningEnabled || !resumed || activity == null
                || !activity.hasWindowFocus() || !supports(mode)) return;
        final int listener = listenerId;
        if ("screenshot".equals(mode) && Build.VERSION.SDK_INT >= 34) {
            stopScreenshot = Android14.watch(activity, () -> deliver("screenshot", listener));
        } else if ("shake".equals(mode)) {
            Sensor accelerometer = sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
            ShakeDetector detector = new ShakeDetector();
            shakeListener = new SensorEventListener() {
                @Override
                public void onSensorChanged(SensorEvent sample) {
                    if (listener != listenerId) return;
                    double x = sample.values[0] / SensorManager.GRAVITY_EARTH;
                    double y = sample.values[1] / SensorManager.GRAVITY_EARTH;
                    double z = sample.values[2] / SensorManager.GRAVITY_EARTH;
                    if (detector.observe(x * x + y * y + z * z, sample.timestamp / 1e9)) {
                        deliver("shake", listener);
                    }
                }

                @Override
                public void onAccuracyChanged(Sensor sensor, int accuracy) {}
            };
            sensors.registerListener(shakeListener, accelerometer, 40_000);
        }
    }

    private void stopListeners() {
        listenerId++;
        if (shakeListener != null) {
            sensors.unregisterListener(shakeListener);
            shakeListener = null;
        }
        if (stopScreenshot != null) {
            stopScreenshot.run();
            stopScreenshot = null;
        }
    }

    private void deliver(String source, int listener) {
        if (channel == null || revision == null || listener != listenerId
                || !resumed || activity == null || !activity.hasWindowFocus()
                || !listeningEnabled || !source.equals(mode)
                || !preferences.getBoolean(source, true)) return;
        Map<String, Object> event = new HashMap<>();
        event.put("mode", source);
        event.put("revision", revision);
        channel.invokeMethod("trigger", event);
    }

    private static final class Android14 {
        static Runnable watch(Activity activity, Runnable callback) {
            Activity.ScreenCaptureCallback listener = callback::run;
            activity.registerScreenCaptureCallback(activity.getMainExecutor(), listener);
            return () -> activity.unregisterScreenCaptureCallback(listener);
        }
    }

    private static final class ShakeDetector {
        private boolean armed = true;
        private double firstPeak = Double.NaN;
        private double cooldownUntil;

        boolean observe(double squaredGravity, double time) {
            if (squaredGravity < 1.45 * 1.45) armed = true;
            if (!armed || time < cooldownUntil || squaredGravity < 2.2 * 2.2) return false;
            armed = false;
            double separation = time - firstPeak;
            if (separation >= 0.08 && separation <= 0.45) {
                cooldownUntil = time + 1.5;
                firstPeak = Double.NaN;
                return true;
            }
            if (!Double.isNaN(separation) && separation < 0.08) return false;
            firstPeak = time;
            return false;
        }
    }

    /** Resumes event delivery for the attached foreground activity. */
    @Override
    public void onActivityResumed(Activity source) {
        if (source != activity) return;
        resumed = true;
        refresh();
    }

    /** Stops delivery as soon as the attached activity pauses. */
    @Override
    public void onActivityPaused(Activity source) {
        if (source != activity) return;
        resumed = false;
        stopListeners();
    }

    /** Ignores creation events for other activities. */
    @Override public void onActivityCreated(Activity source, Bundle state) {}
    /** Listener setup is tied to resume. */
    @Override public void onActivityStarted(Activity source) {}
    /** Listener teardown occurs on pause. */
    @Override public void onActivityStopped(Activity source) {}
    /** Persists preferences separately from activity state. */
    @Override public void onActivitySaveInstanceState(Activity source, Bundle state) {}
    /** ActivityAware handles detachment. */
    @Override public void onActivityDestroyed(Activity source) {}
}
