import Foundation
import AVFoundation
import UIKit
import ARKit

// Camera intrinsics used for photogrammetry / reconstruction
public struct CameraIntrinsics: Codable {
    public var fx: Double
    public var fy: Double
    public var cx: Double
    public var cy: Double
}

// Metadata for a single captured high‑resolution photo
public struct PhotoMetadata {
    public var timestamp: TimeInterval
    public var fileName: String          // e.g. "photo_0001.jpg" (relative to photos folder)
    public var intrinsics: CameraIntrinsics
    public var transform: simd_float4x4
}

/// Manages an AVCaptureSession and captures high‑resolution photos on demand.
/// Photos are written directly to disk (to avoid memory growth) and the caller
/// receives both the URL and associated metadata.
public class PhotoCaptureManager: NSObject, AVCapturePhotoCaptureDelegate {
    private let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private var deviceInput: AVCaptureDeviceInput?

    public var onPhotoCaptured: ((URL?, PhotoMetadata) -> Void)?

    private var currentSaveFolder: URL?
    private var currentMetadata: PhotoMetadata?

    public override init() {
        super.init()
        configureSession()
    }

    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .photo

        guard let device = AVCaptureDevice.default(for: .video) else {
            print("⚠️ No video capture device available for PhotoCaptureManager")
            session.commitConfiguration()
            return
        }

        do {
            let input = try AVCaptureDeviceInput(device: device)
            if session.canAddInput(input) {
                session.addInput(input)
                deviceInput = input
            }
            if session.canAddOutput(output) {
                session.addOutput(output)
            }
            output.isHighResolutionCaptureEnabled = true
        } catch {
            print("⚠️ PhotoCaptureManager configuration failed: \(error)")
        }

        session.commitConfiguration()
    }

    public func startRunning() {
        guard !session.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.session.startRunning()
        }
    }

    public func stopRunning() {
        guard session.isRunning else { return }
        DispatchQueue.global(qos: .background).async { [weak self] in
            self?.session.stopRunning()
        }
    }

    /// Requests a high‑resolution photo capture. The actual file name is derived
    /// from the metadata.fileName and written into the provided save folder
    /// under a `photos/` subdirectory.
    public func capturePhoto(with metadata: PhotoMetadata, saveFolder: URL?) {
        guard session.isRunning else {
            print("⚠️ PhotoCaptureManager session not running; cannot capture photo")
            return
        }

        currentMetadata = metadata
        currentSaveFolder = saveFolder

        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        settings.isHighResolutionPhotoEnabled = true
        output.capturePhoto(with: settings, delegate: self)
    }

    // MARK: - AVCapturePhotoCaptureDelegate

    public func photoOutput(_ output: AVCapturePhotoOutput,
                            didFinishProcessingPhoto photo: AVCapturePhoto,
                            error: Error?) {
        if let err = error {
            print("⚠️ Photo processing error: \(err)")
            return
        }
        guard let data = photo.fileDataRepresentation(),
              let folder = currentSaveFolder,
              let meta = currentMetadata else {
            return
        }

        let fm = FileManager.default
        let photosFolder = folder.appendingPathComponent("photos", isDirectory: true)
        try? fm.createDirectory(at: photosFolder, withIntermediateDirectories: true)

        let fileURL = photosFolder.appendingPathComponent(meta.fileName)

        do {
            try data.write(to: fileURL)

            // Also write a lightweight JSON with timestamp / intrinsics / transform
            let t = meta.transform
            let transformArray: [Float] = [
                t.columns.0.x, t.columns.0.y, t.columns.0.z, t.columns.0.w,
                t.columns.1.x, t.columns.1.y, t.columns.1.z, t.columns.1.w,
                t.columns.2.x, t.columns.2.y, t.columns.2.z, t.columns.2.w,
                t.columns.3.x, t.columns.3.y, t.columns.3.z, t.columns.3.w
            ]

            let wrapper: [String: Any] = [
                "timestamp": meta.timestamp,
                "intrinsics": [
                    "fx": meta.intrinsics.fx,
                    "fy": meta.intrinsics.fy,
                    "cx": meta.intrinsics.cx,
                    "cy": meta.intrinsics.cy
                ],
                "transform": transformArray
            ]

            let jsonURL = photosFolder.appendingPathComponent(
                meta.fileName.replacingOccurrences(of: ".jpg", with: ".json")
            )
            let jsonData = try JSONSerialization.data(withJSONObject: wrapper, options: .prettyPrinted)
            try jsonData.write(to: jsonURL)

            DispatchQueue.main.async { [weak self] in
                self?.onPhotoCaptured?(fileURL, meta)
            }
        } catch {
            print("⚠️ Failed saving high‑res photo: \(error)")
        }
    }
}


