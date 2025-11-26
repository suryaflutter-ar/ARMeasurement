//
//  MaterialCustomizationHandler.swift
//  Runner
//
//  Handles material customization for 3D Paint feature
//

import Flutter
import UIKit
import SceneKit

class MaterialCustomizationHandler {
    
    static func handleMethodCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
        print("📞 MaterialCustomization: Received method call: \(call.method)")
        print("📞 MaterialCustomization: Call arguments: \(String(describing: call.arguments))")
        
        guard let scene = USDZViewer.sharedScene else {
            print("❌ MaterialCustomization: No scene available in USDZViewer.sharedScene")
            result(FlutterError(code: "NO_SCENE", message: "No 3D scene loaded", details: nil))
            return
        }
        
        print("✅ MaterialCustomization: Scene found, processing \(call.method)")
        
        switch call.method {
        case "applyWallColor":
            if let args = call.arguments as? [String: Any],
               let red = args["red"] as? Int,
               let green = args["green"] as? Int,
               let blue = args["blue"] as? Int {
                let color = UIColor(red: CGFloat(red)/255.0, green: CGFloat(green)/255.0, blue: CGFloat(blue)/255.0, alpha: 1.0)
                applyColorToWalls(scene: scene, color: color)
                result(true)
            } else {
                result(false)
            }
            
        case "applyFloorColor":
            if let args = call.arguments as? [String: Any],
               let red = args["red"] as? Int,
               let green = args["green"] as? Int,
               let blue = args["blue"] as? Int {
                let color = UIColor(red: CGFloat(red)/255.0, green: CGFloat(green)/255.0, blue: CGFloat(blue)/255.0, alpha: 1.0)
                applyColorToFloor(scene: scene, color: color)
                result(true)
            } else {
                result(false)
            }
            
        case "hideFurniture":
            hideFurnitureInScene(scene: scene)
            result(true)
            
        case "showFurniture":
            showFurnitureInScene(scene: scene)
            result(true)
            
        case "resetMaterials":
            resetAllMaterials(scene: scene)
            result(true)
            
        case "resetWallMaterials":
            resetWallMaterials(scene: scene)
            result(true)
            
        case "resetFloorMaterials":
            resetFloorMaterials(scene: scene)
            result(true)
            
        case "applyTexture":
            if let args = call.arguments as? [String: Any] {
                let success = applyTexture(arguments: args, scene: scene)
                result(success)
            } else {
                result(false)
            }
            
        case "applyWallTexture":
            if let args = call.arguments as? [String: Any],
               let textureName = args["textureName"] as? String {
                let success = applyWallTexture(scene: scene, textureName: textureName)
                result(success)
            } else {
                result(false)
            }
            
        case "applyFloorTexture":
            if let args = call.arguments as? [String: Any],
               let textureName = args["textureName"] as? String {
                let success = applyFloorTexture(scene: scene, textureName: textureName)
                result(success)
            } else {
                result(false)
            }
            
        case "debugTextureLoading":
            // Debug method to test texture loading and return results to Flutter
            if let args = call.arguments as? [String: Any],
               let textureName = args["textureName"] as? String {
                let debugInfo = USDZPaintViewer.debugTextureLoading(textureName: textureName)
                result(debugInfo)
            } else {
                result(["error": "Invalid arguments"])
            }
            
        default:
            result(FlutterMethodNotImplemented)
        }
    }
    
    // MARK: - Color Application
    
    private static func applyColorToWalls(scene: SCNScene, color: UIColor) {
        scene.rootNode.enumerateChildNodes { node, _ in
            let nodeName = node.name?.lowercased() ?? ""
            
            if nodeName.contains("wall") {
                if let geometry = node.geometry {
                    let material = SCNMaterial()
                    material.diffuse.contents = color
                    material.lightingModel = .physicallyBased
                    material.metalness.contents = 0.0
                    material.roughness.contents = 0.8
                    geometry.materials = [material]
                    print("🎨 Applied color to wall: \(node.name ?? "unnamed")")
                }
            }
        }
    }
    
    private static func applyColorToFloor(scene: SCNScene, color: UIColor) {
        scene.rootNode.enumerateChildNodes { node, _ in
            let nodeName = node.name?.lowercased() ?? ""
            
            if nodeName.contains("floor") {
                if let geometry = node.geometry {
                    let material = SCNMaterial()
                    material.diffuse.contents = color
                    material.lightingModel = .physicallyBased
                    material.metalness.contents = 0.0
                    material.roughness.contents = 0.6
                    geometry.materials = [material]
                    print("🎨 Applied color to floor: \(node.name ?? "unnamed")")
                }
            }
        }
    }
    
    // MARK: - Furniture Visibility
    
    private static func hideFurnitureInScene(scene: SCNScene) {
        scene.rootNode.enumerateChildNodes { node, _ in
            let nodeName = node.name?.lowercased() ?? ""
            
            if nodeName.contains("object") ||
               nodeName.contains("furniture") ||
               nodeName.contains("table") ||
               nodeName.contains("chair") ||
               nodeName.contains("sofa") ||
               nodeName.contains("bed") ||
               nodeName.contains("cabinet") ||
               nodeName.contains("storage") {
                node.isHidden = true
                print("🎨 Hidden furniture node: \(node.name ?? "unnamed")")
            }
        }
    }
    
    private static func showFurnitureInScene(scene: SCNScene) {
        scene.rootNode.enumerateChildNodes { node, _ in
            node.isHidden = false
        }
    }
    
    // MARK: - Material Reset
    
    private static func resetAllMaterials(scene: SCNScene) {
        // Reset all materials to original state
        scene.rootNode.enumerateChildNodes { node, _ in
            if let geometry = node.geometry {
                // Reset to original materials if stored, otherwise use default white
                let material = SCNMaterial()
                material.diffuse.contents = UIColor.white
                material.lightingModel = .physicallyBased
                material.metalness.contents = 0.0
                material.roughness.contents = 0.8
                geometry.materials = [material]
                print("🎨 Reset materials for: \(node.name ?? "unnamed")")
            }
        }
    }
    
    private static func resetWallMaterials(scene: SCNScene) {
        scene.rootNode.enumerateChildNodes { node, _ in
            let nodeName = node.name?.lowercased() ?? ""
            
            if nodeName.contains("wall") {
                if let geometry = node.geometry {
                    // Restore original materials if available
                    if let originalMaterials = USDZViewer.originalMaterials[node] {
                        geometry.materials = originalMaterials
                        print("🎨 Restored original wall materials: \(node.name ?? "unnamed")")
                    } else {
                        // Fallback to white material if no originals stored
                        let material = SCNMaterial()
                        material.diffuse.contents = UIColor.white
                        material.lightingModel = .physicallyBased
                        material.metalness.contents = 0.0
                        material.roughness.contents = 0.8
                        geometry.materials = [material]
                        print("🎨 Reset wall colors to default (no originals): \(node.name ?? "unnamed")")
                    }
                }
            }
        }
    }
    
    private static func resetFloorMaterials(scene: SCNScene) {
        scene.rootNode.enumerateChildNodes { node, _ in
            let nodeName = node.name?.lowercased() ?? ""
            
            if nodeName.contains("floor") {
                if let geometry = node.geometry {
                    // Restore original materials if available
                    if let originalMaterials = USDZViewer.originalMaterials[node] {
                        geometry.materials = originalMaterials
                        print("🎨 Restored original floor materials: \(node.name ?? "unnamed")")
                    } else {
                        // Fallback to white material if no originals stored
                        let material = SCNMaterial()
                        material.diffuse.contents = UIColor.white
                        material.lightingModel = .physicallyBased
                        material.metalness.contents = 0.0
                        material.roughness.contents = 0.8
                        geometry.materials = [material]
                        print("🎨 Reset floor colors to default (no originals): \(node.name ?? "unnamed")")
                    }
                }
            }
        }
    }
    
    // MARK: - Texture Application
    
    private static func applyTexture(arguments: [String: Any], scene: SCNScene) -> Bool {
        guard let nodeName = arguments["nodeName"] as? String,
              let texturePath = arguments["texturePath"] as? String else {
            print("❌ Missing nodeName or texturePath in arguments")
            return false
        }

        // Load texture image
        var textureImage: UIImage?
        if let image = UIImage(named: texturePath) {
            textureImage = image // from Assets
        } else if FileManager.default.fileExists(atPath: texturePath) {
            textureImage = UIImage(contentsOfFile: texturePath) // from file system
        }

        guard let finalTexture = textureImage else {
            print("❌ Texture not found at path: \(texturePath)")
            return false
        }

        // Find and apply texture to specific node
        if let node = scene.rootNode.childNode(withName: nodeName, recursively: true) {
            applyTextureToNode(node: node, texture: finalTexture, nodeName: nodeName)
            print("✅ Applied texture to node \(nodeName)")
            return true
        } else {
            print("❌ Node \(nodeName) not found in scene")
            return false
        }
    }
    
    private static func applyWallTexture(scene: SCNScene, textureName: String) -> Bool {
        guard let textureImage = loadTextureImage(name: textureName) else {
            print("❌ Failed to load texture: \(textureName)")
            return false
        }
        
        var appliedCount = 0
        scene.rootNode.enumerateChildNodes { node, _ in
            let nodeName = node.name?.lowercased() ?? ""
            
            // Check if this is a wall node
            if nodeName.contains("wall") || nodeName.contains("surface") {
                if let geometry = node.geometry {
                    applyTextureToNode(node: node, texture: textureImage, nodeName: nodeName)
                    appliedCount += 1
                }
            }
        }
        
        print("🎨 Applied wall texture '\(textureName)' to \(appliedCount) nodes")
        return appliedCount > 0
    }
    
    private static func applyFloorTexture(scene: SCNScene, textureName: String) -> Bool {
        print("🎨 MaterialCustomization: applyFloorTexture called with textureName: \(textureName)")
        print("🎨 MaterialCustomization: Scene has \(scene.rootNode.childNodes.count) child nodes")
        
        guard let textureImage = loadTextureImage(name: textureName) else {
            print("❌ MaterialCustomization: Failed to load floor texture: \(textureName)")
            return false
        }
        
        print("✅ MaterialCustomization: Successfully loaded texture image: \(textureName)")
        
        var appliedCount = 0
        var totalNodes = 0
        var allNodeNames: [String] = []
        
        // First pass: collect all node names for debugging
        scene.rootNode.enumerateChildNodes { node, _ in
            totalNodes += 1
            let nodeName = node.name?.lowercased() ?? "unnamed"
            allNodeNames.append(nodeName)
            print("🔍 MaterialCustomization: Node \(totalNodes): '\(nodeName)' - Geometry: \(node.geometry != nil)")
        }
        
        print("🔍 MaterialCustomization: All node names: \(allNodeNames)")
        
        // Second pass: apply textures with broader matching
        scene.rootNode.enumerateChildNodes { node, _ in
            let nodeName = node.name?.lowercased() ?? "unnamed"
            
            // Try multiple patterns to find floor nodes
            let isFloorNode = nodeName.contains("floor") ||
                             nodeName.contains("ground") ||
                             nodeName.contains("surface") ||
                             nodeName.contains("plane") ||
                             nodeName.contains("base") ||
                             nodeName.contains("bottom")
            
            if isFloorNode {
                if let geometry = node.geometry {
                    print("✅ MaterialCustomization: Applying texture to floor node: '\(nodeName)'")
                    applyTextureToNode(node: node, texture: textureImage, nodeName: nodeName)
                    appliedCount += 1
                } else {
                    print("⚠️ MaterialCustomization: Floor node '\(nodeName)' has no geometry")
                }
            }
        }
        
        print("🎨 MaterialCustomization: Applied floor texture '\(textureName)' to \(appliedCount) out of \(totalNodes) total nodes")
        
        // If no specific floor nodes found, try applying to all nodes with geometry (fallback)
        if appliedCount == 0 {
            print("⚠️ MaterialCustomization: No specific floor nodes found, trying fallback approach...")
            scene.rootNode.enumerateChildNodes { node, _ in
                let nodeName = node.name?.lowercased() ?? "unnamed"
                if let geometry = node.geometry {
                    print("🔄 MaterialCustomization: Fallback - applying texture to node: '\(nodeName)'")
                    applyTextureToNode(node: node, texture: textureImage, nodeName: nodeName)
                    appliedCount += 1
                }
            }
            print("🎨 MaterialCustomization: Fallback applied texture to \(appliedCount) nodes")
        }
        
        return appliedCount > 0
    }
    
    private static func applyTextureToNode(node: SCNNode, texture: UIImage, nodeName: String) {
        guard let geometry = node.geometry else { return }
        
        // Create new material with texture
        let material = SCNMaterial()
        material.diffuse.contents = texture
        material.diffuse.wrapS = .repeat
        material.diffuse.wrapT = .repeat
        material.lightingModel = .physicallyBased
        material.isDoubleSided = true
        
        // Apply texture scaling for realistic appearance
        if nodeName.contains("wall") {
            material.diffuse.contentsTransform = SCNMatrix4MakeScale(4.0, 4.0, 1.0)
        } else if nodeName.contains("floor") {
            material.diffuse.contentsTransform = SCNMatrix4MakeScale(6.0, 6.0, 1.0)
        }
        
        geometry.materials = [material]
    }
    
    // MARK: - Texture Loading Helpers
    
    private static func loadTextureImage(name: String) -> UIImage? {
        // Handle "none" case
        if name == "none" {
            return nil
        }
        
        // Method 1: Try direct load from assets catalog (most common)
        if let image = UIImage(named: name) {
            return image
        }
        
        // Method 2: Try with .jpg extension
        if let image = UIImage(named: "\(name).jpg") {
            return image
        }
        
        // Method 3: Try with .png extension
        if let image = UIImage(named: "\(name).png") {
            return image
        }
        
        // Method 4: Try loading from file path in bundle
        if let image = loadTextureFromBundle(name: name) {
            return image
        }
        
        print("❌ Failed to load texture: '\(name)'")
        return nil
    }
    
    private static func loadTextureFromBundle(name: String) -> UIImage? {
        let possiblePaths = [
            name,
            "\(name).jpg",
            "\(name).png",
            "assets/textures/\(name)",
            "assets/textures/\(name).jpg",
            "assets/textures/\(name).png",
            "Textures/\(name)",
            "Textures/\(name).jpg",
            "Textures/\(name).png",
            "textures/\(name)",
            "textures/\(name).jpg",
            "textures/\(name).png"
        ]
        
        for path in possiblePaths {
            // Remove extension for this method
            let resourceName = (path as NSString).deletingPathExtension
            let pathExtension = (path as NSString).pathExtension
            let fileExtension = pathExtension.isEmpty ? nil : pathExtension
            
            if let bundlePath = Bundle.main.path(forResource: resourceName, ofType: fileExtension) {
                if let image = UIImage(contentsOfFile: bundlePath) {
                    return image
                }
            }
        }
        
        return nil
    }
}

