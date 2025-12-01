//
//  LiDARRoomScanHandler.swift
//  Runner
//
//  LiDAR Room Scan Handler - Handles LiDAR room scanning functionality
//

import UIKit
import Flutter
import ARKit
import RealityKit

class LiDARRoomScanHandler: NSObject {
    private var roomScannerController: RoomScannerController?
    private var hybridScanManager: ScanManager?
    private var eventChannel: FlutterEventChannel?
    private var eventHandler: RoomScannerEventHandler?
    private var flutterViewController: FlutterViewController?
    private var arViewFactory: ARViewFactory?

    init(messenger: FlutterBinaryMessenger, controller: FlutterViewController) {
        super.init()
        self.flutterViewController = controller
        
        // Method Channel for commands
        let methodChannel = FlutterMethodChannel(
            name: "ar_measurement/lidar_room_scan",
            binaryMessenger: controller.binaryMessenger
        )

        // Event Channel for real-time updates
        eventChannel = FlutterEventChannel(
            name: "ar_measurement/lidar_room_scan_events",
            binaryMessenger: controller.binaryMessenger
        )

        // Setup factory for ARView
        arViewFactory = ARViewFactory()
        let registrar = (UIApplication.shared.delegate as? FlutterAppDelegate)?.registrar(forPlugin: "LiDARRoomScanARView")
        registrar?.register(
            arViewFactory!,
            withId: "ar_measurement/lidar_ar_view"
        )

        // Create event handler (controller will be set later)
        eventHandler = RoomScannerEventHandler()
        eventChannel?.setStreamHandler(eventHandler)

        methodChannel.setMethodCallHandler { [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) in
            self?.handleMethodCall(call, result: result)
        }
        
        print("🔌 LiDARRoomScanHandler: Registered successfully")
    }

    private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        print("🔌 LiDARRoomScanHandler: Received method call: \(call.method)")
        
        switch call.method {
        case "checkLiDARAvailability":
            let available = ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification)
            print("🔌 LiDARRoomScanHandler: checkLiDARAvailability called")
            print("🔌 LiDARRoomScanHandler: ARWorldTrackingConfiguration.isSupported: \(ARWorldTrackingConfiguration.isSupported)")
            print("🔌 LiDARRoomScanHandler: supportsSceneReconstruction(.meshWithClassification): \(available)")
            print("🔌 LiDARRoomScanHandler: Returning LiDAR available: \(available)")
            result(available)

        case "startRoomScan":
            guard roomScannerController == nil, hybridScanManager == nil else {
                result(FlutterError(code: "ALREADY_SCANNING", message: "Scan already in progress", details: nil))
                return
            }

            guard let arView = arViewFactory?.arView else {
                result(FlutterError(code: "NO_ARVIEW", message: "ARView not initialized", details: nil))
                return
            }

            guard let controller = flutterViewController else {
                result(FlutterError(code: "NO_CONTROLLER", message: "FlutterViewController not available", details: nil))
                return
            }

            let methodChannel = FlutterMethodChannel(
                name: "ar_measurement/lidar_room_scan",
                binaryMessenger: controller.binaryMessenger
            )

            roomScannerController = RoomScannerController(channel: methodChannel, arView: arView)
            // Connect event handler to controller
            eventHandler?.setController(roomScannerController)
            roomScannerController?.startRoomScan()
            result(true)

        case "stopRoomScan":
            roomScannerController?.stopRoomScan()
            result(true)

        case "pauseRoomScan":
            roomScannerController?.pauseRoomScan()
            result(true)

        case "resumeRoomScan":
            roomScannerController?.resumeRoomScan()
            result(true)

        case "clearRoomScan":
            roomScannerController?.clearRoomScan()
            // Clear controller references to allow new scan to start
            roomScannerController = nil
            hybridScanManager = nil
            result(true)

        case "getRoomStatistics":
            if let stats = roomScannerController?.getRoomStatistics() {
                result(stats)
            } else {
                result(FlutterError(code: "NO_SCANNER", message: "Scanner not initialized", details: nil))
            }

        case "exportRoomMesh":
            guard let args = call.arguments as? [String: Any],
                  let format = args["format"] as? String else {
                result(FlutterError(code: "INVALID_ARGS", message: "Invalid arguments", details: nil))
                return
            }

            let includeTexture = args["includeTexture"] as? Bool ?? true

            Task {
                do {
                    let path = try await roomScannerController?.exportRoomMesh(
                        format: format,
                        includeTexture: includeTexture
                    )
                    result(path)
                } catch {
                    result(FlutterError(code: "EXPORT_FAILED", message: error.localizedDescription, details: nil))
                }
            }

        // MARK: - Hybrid scan (Pipeline C)

        case "startHybridScan":
            guard roomScannerController == nil, hybridScanManager == nil else {
                result(FlutterError(code: "ALREADY_SCANNING", message: "Scan already in progress", details: nil))
                return
            }

            guard let arView = arViewFactory?.arView else {
                result(FlutterError(code: "NO_ARVIEW", message: "ARView not initialized", details: nil))
                return
            }

            let scanManager = ScanManager(session: arView.session, arView: arView)
            hybridScanManager = scanManager
            do {
                try scanManager.start()
                result(true)
            } catch {
                hybridScanManager = nil
                result(FlutterError(code: "HYBRID_START_FAILED", message: error.localizedDescription, details: nil))
            }

        case "stopHybridScan":
            hybridScanManager?.stop()
            result(true)

        case "exportHybridScan":
            guard let manager = hybridScanManager else {
                result(FlutterError(code: "NO_HYBRID_SCAN", message: "Hybrid scan not started", details: nil))
                return
            }

            Task {
                do {
                    let path = try await manager.exportZip()
                    result(path)
                } catch {
                    result(FlutterError(code: "HYBRID_EXPORT_FAILED", message: error.localizedDescription, details: nil))
                }
            }

        default:
            result(FlutterMethodNotImplemented)
        }
    }
}

// MARK: - Event Stream Handler

class RoomScannerEventHandler: NSObject, FlutterStreamHandler {
    private var eventSink: FlutterEventSink?
    private weak var controller: RoomScannerController?

    func setController(_ controller: RoomScannerController?) {
        self.controller = controller
        // If event sink is already set, pass it to the controller
        if let sink = eventSink {
            controller?.setEventSink(sink)
        }
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        // Pass event sink to controller if it exists
        controller?.setEventSink(events)
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        controller?.setEventSink(nil)
        return nil
    }
}

// MARK: - ARView Factory

class ARViewFactory: NSObject, FlutterPlatformViewFactory {
    var arView: ARView?

    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        return ARViewWrapper(frame: frame, arViewFactory: self)
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        return FlutterStandardMessageCodec.sharedInstance()
    }
}

class ARViewWrapper: NSObject, FlutterPlatformView {
    private let _arView: ARView

    init(frame: CGRect, arViewFactory: ARViewFactory) {
        _arView = ARView(frame: frame)
        // Set background to camera feed so camera is visible
        _arView.environment.background = .cameraFeed()
        
        // Don't start AR session automatically - wait for explicit start via startRoomScan
        // This prevents camera errors if permissions aren't granted yet
        // The session will be started when the user taps "Start Scan"
        
        arViewFactory.arView = _arView
        super.init()
    }

    func view() -> UIView {
        return _arView
    }
}

