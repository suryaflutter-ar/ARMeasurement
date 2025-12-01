import Foundation
import ARKit
import RealityKit

/// Orchestrates the hybrid capture pipeline (Pipeline C) using a single ARSession.
final class ScanManager: NSObject, ARSessionDelegate {
    private let session: ARSession
    private weak var arView: ARView?

    private var scanPaths: FileUtils.ScanPaths?
    private var manifestBuilder: ManifestBuilder?

    private var meshManager: MeshCaptureManager?
    private var photoManager: PhotoFrameCaptureManager?
    private var depthManager: DepthCaptureManager?

    private var isRunning: Bool = false
    private var nextFrameIndex: Int = 0

    init(session: ARSession, arView: ARView) {
        self.session = session
        self.arView = arView
        super.init()
    }

    /// Starts a new hybrid scan: creates folders, configures ARSession, and begins capture.
    func start() throws {
        guard !isRunning else { return }

        let paths = try FileUtils.createScanFolder()
        self.scanPaths = paths

        let manifest = ManifestBuilder()
        self.manifestBuilder = manifest

        self.meshManager = MeshCaptureManager(meshFolder: paths.meshFolder, manifest: manifest)
        self.photoManager = PhotoFrameCaptureManager(photosFolder: paths.photosFolder, manifest: manifest)
        self.depthManager = DepthCaptureManager(depthFolder: paths.depthFolder)

        session.delegate = self

        let config = ARWorldTrackingConfiguration()
        config.sceneReconstruction = .meshWithClassification
        config.environmentTexturing = .automatic
        config.planeDetection = [.vertical, .horizontal]
        config.worldAlignment = .gravity
        config.isAutoFocusEnabled = true
        // Request both raw and smoothed scene depth when available.
        if #available(iOS 14.0, *) {
            if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
                config.frameSemantics.insert(.sceneDepth)
            }
            if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
                config.frameSemantics.insert(.smoothedSceneDepth)
            }
        }

        session.run(config, options: [.resetTracking, .removeExistingAnchors])
        // Visualize ARKit's scene reconstruction mesh so the user can see
        // which areas have been scanned (similar to the normal room scan).
        arView?.debugOptions.insert(.showSceneUnderstanding)
        isRunning = true
        nextFrameIndex = 1
        print("🚀 ScanManager: Hybrid scan started at \(paths.root.path)")
    }

    /// Stops capture, keeps ARSession running (camera visible) and writes manifest.json.
    func stop() {
        guard isRunning else { return }
        isRunning = false
        // Don't pause session - keep camera running
        // session.pause()  // Commented out to keep camera visible
        arView?.debugOptions.remove(.showSceneUnderstanding)
        print("⏸️ ScanManager: Hybrid scan stopped - camera still running")
        if let root = scanPaths?.root, let manifest = manifestBuilder {
            do {
                try manifest.writeManifest(to: root)
                print("📄 ScanManager: wrote scan_manifest.json to \(root.path)")
            } catch {
                print("⚠️ ScanManager: failed to write manifest \(error)")
            }
        }
    }

    /// Zips the scan folder and returns the zip file path.
    func exportZip() async throws -> String {
        guard let root = scanPaths?.root else {
            throw NSError(domain: "ScanPipeline", code: 30, userInfo: [
                NSLocalizedDescriptionKey: "Scan folder not available"
            ])
        }
        print("📤 ScanManager: starting hybrid ZIP export from \(root.path)")
        let zipURL = try await ZipExporter.exportScan(at: root)
        print("🎉 ScanManager: hybrid ZIP export success at \(zipURL.path)")
        return zipURL.path
    }

    // MARK: - ARSessionDelegate

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        guard isRunning else { return }
        for anchor in anchors {
            if let meshAnchor = anchor as? ARMeshAnchor {
                meshManager?.process(anchor: meshAnchor)
            }
        }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        guard isRunning else { return }
        for anchor in anchors {
            if let meshAnchor = anchor as? ARMeshAnchor {
                meshManager?.process(anchor: meshAnchor)
            }
        }
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard isRunning else { return }
        // Ensure depth data is available for this frame; if not, skip entirely so
        // we never create a photo without a matching depth/confidence.
        if #available(iOS 14.0, *) {
            guard (frame.smoothedSceneDepth ?? frame.sceneDepth) != nil else {
                return
            }
        } else {
            // iOS 13 and below don't support scene depth
            return
        }
        guard let photoManager = photoManager,
              let depthManager = depthManager,
              let manifest = manifestBuilder else {
            return
        }

        // Only advance the shared frame index when we actually capture a keyframe.
        let currentIndex = nextFrameIndex
        if let photoInfo = photoManager.processFrame(frame, frameIndex: currentIndex) {
            // Capture matching depth for this RGB frame.
            if #available(iOS 14.0, *) {
                depthManager.processFrame(frame, frameIndex: currentIndex)
            }

            let photoPath = "photos/\(photoInfo.fileName)"
            let depthPath = String(format: "depth/frame_%05d.png", currentIndex)

            manifest.addFrame(
                timestamp: photoInfo.timestamp,
                photoPath: photoPath,
                depthPath: depthPath,
                intrinsics: photoInfo.intrinsics,
                transform: photoInfo.transform,
                width: photoInfo.width,
                height: photoInfo.height
            )

            nextFrameIndex += 1
            print("🧩 ScanManager: recorded hybrid frame \(currentIndex)")

            // Auto‑stop after 2000 captured frames to avoid unbounded scans.
            if nextFrameIndex >= 2000 {
                stop()
            }
        }
    }
}


