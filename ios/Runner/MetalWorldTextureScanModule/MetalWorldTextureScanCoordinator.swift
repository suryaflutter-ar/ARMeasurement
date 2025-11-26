//
//  MetalWorldTextureScanCoordinator.swift
//  AR Measurement
//
//  Created by GPT-5 Codex integration.
//

import Foundation
import UIKit

enum MetalWorldTextureScanCoordinatorError: Error {
    case alreadyPresenting
    case rootViewControllerUnavailable
    case presentationFailed
    case notPresenting
}

struct MetalWorldTextureScanPayload {
    let status: String
    let meshPath: String?
    let texturePath: String?
    let usdzPath: String?
    
    func toDictionary() -> [String: Any] {
        var payload: [String: Any] = [
            "status": status
        ]
        if let meshPath {
            payload["meshPath"] = meshPath
        }
        if let texturePath {
            payload["texturePath"] = texturePath
        }
        if let usdzPath {
            payload["usdzPath"] = usdzPath
        }
        return payload
    }
}

final class MetalWorldTextureScanCoordinator: NSObject {
    private weak var rootViewController: UIViewController?
    private var presentedController: ScanViewController?
    private var completion: ((Result<MetalWorldTextureScanPayload, Error>) -> Void)?
    private var hasReachedViewingState = false
    
    init(rootViewController: UIViewController) {
        self.rootViewController = rootViewController
        super.init()
    }
    
    func presentScan(arguments: [String: Any]? = nil,
                     completion: @escaping (Result<MetalWorldTextureScanPayload, Error>) -> Void) {
        guard self.completion == nil else {
            completion(.failure(MetalWorldTextureScanCoordinatorError.alreadyPresenting))
            return
        }
        guard let rootViewController = rootViewController else {
            completion(.failure(MetalWorldTextureScanCoordinatorError.rootViewControllerUnavailable))
            return
        }
        
        let scanViewController = ScanViewController()
        scanViewController.integrationDelegate = self
        scanViewController.modalPresentationStyle = .fullScreen
        
        self.presentedController = scanViewController
        self.completion = completion
        self.hasReachedViewingState = false
        
        DispatchQueue.main.async {
            rootViewController.present(scanViewController, animated: true, completion: nil)
        }
    }
    
    @discardableResult
    func dismissScan(status: String = "cancelled") -> Bool {
        guard let presentedController = presentedController else {
            completion?(.failure(MetalWorldTextureScanCoordinatorError.notPresenting))
            completion = nil
            return false
        }
        handleDismissRequest(from: presentedController, status: status)
        return true
    }
    
    private func handleDismissRequest(from controller: ScanViewController, status: String) {
        print("📦 MetalWorldTextureScanCoordinator: handleDismissRequest called")
        print("   Status: \(status)")
        print("   hasReachedViewingState: \(hasReachedViewingState)")
        print("   lastExportResult: \(controller.lastExportResult != nil ? "exists" : "nil")")
        
        let exportData: (mesh: String?, texture: String?, usdz: String?)
        // Only export if status is "completed" (from Export button) and we have stored export result
        if status == "completed" {
            // Use stored export result if available (from Export button)
            if let storedExport = controller.lastExportResult {
                exportData = (storedExport.meshURL.path, storedExport.textureURL?.path, storedExport.usdzURL?.path)
                print("✅ Using stored export result")
                print("   Mesh: \(exportData.mesh ?? "nil")")
                print("   Texture: \(exportData.texture ?? "nil")")
                print("   USDZ: \(exportData.usdz ?? "nil")")
            } else if hasReachedViewingState, let export = controller.exportLatestScan() {
                // Fallback: try to export if in viewing state
            exportData = (export.meshURL.path, export.textureURL?.path, export.usdzURL?.path)
                print("✅ Using fallback export")
            } else {
                exportData = (nil, nil, nil)
                print("⚠️ No export data available")
            }
        } else {
            // Cancelled - no export
            exportData = (nil, nil, nil)
            print("⚠️ Status is not 'completed' - no export")
        }
        
        let payload = MetalWorldTextureScanPayload(status: status,
                                                   meshPath: exportData.mesh,
                                                   texturePath: exportData.texture,
                                                   usdzPath: exportData.usdz)
        
        print("📦 MetalWorldTextureScanCoordinator: Payload status=\(status), usdzPath=\(exportData.usdz ?? "nil")")
        
        DispatchQueue.main.async {
            controller.dismiss(animated: true) {
                self.presentedController = nil
                if let completion = self.completion {
                    completion(.success(payload))
                }
                self.completion = nil
                self.hasReachedViewingState = false
            }
        }
    }
}

extension MetalWorldTextureScanCoordinator: ScanViewControllerIntegrationDelegate {
    func scanViewController(_ controller: ScanViewController, didUpdateState state: ScanState) {
        if state == .viewing {
            hasReachedViewingState = true
        }
    }
    
    func scanViewControllerDidRequestDismiss(_ controller: ScanViewController, isCancelled: Bool = false) {
        print("📦 MetalWorldTextureScanCoordinator: scanViewControllerDidRequestDismiss called")
        print("   isCancelled: \(isCancelled)")
        print("   hasReachedViewingState: \(hasReachedViewingState)")
        
        // If explicitly cancelled (Close button), always cancel without export
        // Otherwise, if in viewing state, it's a completed export
        let status = isCancelled ? "cancelled" : (hasReachedViewingState ? "completed" : "cancelled")
        print("   Determined status: \(status)")
        handleDismissRequest(from: controller, status: status)
    }
}

