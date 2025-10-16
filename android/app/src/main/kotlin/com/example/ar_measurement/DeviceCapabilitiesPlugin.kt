package com.example.ar_measurement

import android.content.Context
import android.content.pm.PackageManager
import android.hardware.camera2.CameraManager
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

class DeviceCapabilitiesPlugin: FlutterPlugin, MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "ar_measurement/device")
        channel.setMethodCallHandler(this)
        context = flutterPluginBinding.applicationContext
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "getAndroidCapabilities" -> getAndroidCapabilities(result)
            "getDeviceModel" -> getDeviceModel(result)
            "getOSVersion" -> getOSVersion(result)
            else -> result.notImplemented()
        }
    }

    private fun getAndroidCapabilities(result: Result) {
        val capabilities = mutableMapOf<String, Any>()
        
        // Most Android devices don't have LiDAR
        capabilities["hasLiDAR"] = false
        
        // Check for depth camera
        capabilities["hasDepthCamera"] = hasDepthCamera()
        
        capabilities["hasARKit"] = false
        
        // Check ARCore support
        capabilities["hasARCore"] = hasARCoreSupport()
        
        // Get device info
        capabilities["deviceModel"] = getDeviceModelString()
        capabilities["osVersion"] = Build.VERSION.RELEASE
        
        // Get supported features
        capabilities["supportedFeatures"] = getSupportedFeatures()
        
        result.success(capabilities)
    }

    private fun getDeviceModel(result: Result) {
        result.success(getDeviceModelString())
    }

    private fun getOSVersion(result: Result) {
        result.success(Build.VERSION.RELEASE)
    }

    private fun getDeviceModelString(): String {
        return "${Build.MANUFACTURER} ${Build.MODEL}"
    }

    private fun hasDepthCamera(): Boolean {
        return try {
            val cameraManager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            val cameraIds = cameraManager.cameraIdList
            
            for (cameraId in cameraIds) {
                val characteristics = cameraManager.getCameraCharacteristics(cameraId)
                val capabilities = characteristics.get(
                    android.hardware.camera2.CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES
                )
                
                capabilities?.let {
                    for (capability in it) {
                        if (capability == android.hardware.camera2.CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_DEPTH_OUTPUT) {
                            return true
                        }
                    }
                }
            }
            false
        } catch (e: Exception) {
            false
        }
    }

    private fun hasARCoreSupport(): Boolean {
        return try {
            context.packageManager.hasSystemFeature("android.hardware.camera.ar")
        } catch (e: Exception) {
            false
        }
    }

    private fun getSupportedFeatures(): List<String> {
        val features = mutableListOf<String>()
        
        features.add("basic_camera")
        features.add("photo_processing")
        
        if (hasARCoreSupport()) {
            features.add("arcore")
            features.add("plane_detection")
        }
        
        if (hasDepthCamera()) {
            features.add("depth_estimation")
            features.add("enhanced_measurement")
        }
        
        if (context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA)) {
            features.add("camera")
        }
        
        if (context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_AUTOFOCUS)) {
            features.add("autofocus")
        }
        
        if (context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_FLASH)) {
            features.add("flash")
        }
        
        return features
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }
}
