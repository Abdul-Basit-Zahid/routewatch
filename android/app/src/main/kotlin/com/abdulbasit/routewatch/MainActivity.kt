package com.abdulbasit.routewatch

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterActivity() {
  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.abdulbasit.routewatch/compass")
      .setStreamHandler(CompassStreamHandler(applicationContext))
  }
}

private class CompassStreamHandler(private val context: Context) : EventChannel.StreamHandler, SensorEventListener {
  private var sensorManager: SensorManager? = null
  private var events: EventChannel.EventSink? = null
  private var lastSentMs = 0L
  private val rotationMatrix = FloatArray(9)
  private val orientation = FloatArray(3)

  override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
    events = sink
    val manager = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return
    val sensor = manager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
      ?: manager.getDefaultSensor(Sensor.TYPE_GEOMAGNETIC_ROTATION_VECTOR)
      ?: return
    sensorManager = manager
    manager.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI)
  }

  override fun onCancel(arguments: Any?) {
    sensorManager?.unregisterListener(this)
    sensorManager = null
    events = null
  }

  override fun onSensorChanged(event: SensorEvent) {
    val now = System.currentTimeMillis()
    if (now - lastSentMs < 50) return
    lastSentMs = now
    SensorManager.getRotationMatrixFromVector(rotationMatrix, event.values)
    SensorManager.getOrientation(rotationMatrix, orientation)
    events?.success(orientation[0].toDouble())
  }

  override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
}
