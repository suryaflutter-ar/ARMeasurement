//
//  ScanViewController.swift
//  scanUrBuddy
//
//  Created by Quentin Reiser on 2/23/22.
//  Copyright © 2022 Metal by Example. All rights reserved.
//

import Foundation
import UIKit
import ARKit
import MetalKit
import SceneKit
import SceneKit.ModelIO
import VideoToolbox


enum ScanState: Int, CaseIterable {
    case idle
    case scanning
    case viewing
}

protocol ScanViewControllerIntegrationDelegate: AnyObject {
    func scanViewController(_ controller: ScanViewController, didUpdateState state: ScanState)
    func scanViewControllerDidRequestDismiss(_ controller: ScanViewController, isCancelled: Bool)
}


class ScanViewController: UIViewController, MTKViewDelegate, ARSessionDelegate, ARSCNViewDelegate, RendererDelegate {
    
    weak var integrationDelegate: ScanViewControllerIntegrationDelegate?
    
    var session: ARSession!
    var wConfig: ARWorldTrackingConfiguration!
    var sConfig: ARWorldTrackingConfiguration!
    var renderer: Renderer!
    var mtkView: MTKView!
    
    var state: ScanState = .idle
    
    var arView: ARSCNView!
    var arBounds: CGRect!
    
    var scanButton: UIButton!
    var tLabel: UILabel!
    
    var scanNode: SCNNode!
    var scanTexture: UIImage!
    var textureImgs: [Int: UIImage] = [:]
    var lastExportResult: (meshURL: URL, textureURL: URL?, usdzURL: URL?)? = nil
    
    var allVerts: [[SCNVector3]] = []
    var allNorms: [[SCNVector3]] = []
    var allTCrds: [[vector_float2]] = []
    
    var cVerts: [SCNVector3] = []
    var cNorms: [SCNVector3] = []
    var cTCrds: [vector_float2] = []
    var nFaces: [[UInt32]] = []
    
    var defaults: UserDefaults!
    var hapty: UIImpactFeedbackGenerator!
    private var closeButton: UIButton?
    private var loadingOverlay: UIView?
    private var isExporting: Bool = false
    
    
    override func viewDidLoad() {
        
        super.viewDidLoad()

        session = ARSession()
        session.delegate = self
        
        wConfig = ARWorldTrackingConfiguration()
        if #available(iOS 13.4, *) {
            wConfig.sceneReconstruction = .mesh
        }
        if #available(iOS 14.0, *) {
            wConfig.frameSemantics.insert(.sceneDepth)
        }
        
        mtkView = MTKView(frame: view.frame)
        view.addSubview(mtkView)

        mtkView.device = MTLCreateSystemDefaultDevice()
        mtkView.backgroundColor = .black
        mtkView.delegate = self

        renderer = Renderer(session: session, view: mtkView)
        renderer.delegate = self
        
        setupControls()
        setupIntegrationControls()
        
        defaults = UserDefaults.standard
    }
    
        
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        session.run(wConfig)
        
        // Auto-start scanning immediately
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.startScanning()
        }
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        
        session.pause()
    }
    
    func reset() {
        
        print("resetting")
        textureImgs = [:]
        
        allVerts = []
        allNorms = []
        allTCrds = []
        
        cVerts = []
        cNorms = []
        cTCrds = []
        nFaces = []
        
        renderer.worldMeshes = []
        renderer.textureCloud = []
        
        arView.removeFromSuperview()
        session.run(wConfig)
    }
    
    
    func startScanning() {
        guard state == .idle else { return }
        
        state = .scanning
        renderer.state = .scanning
        
            // place box in front of you and start scanning
        guard let currentFrame = session.currentFrame else {
            // Wait a bit for frame to be available
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.startScanning()
            }
            return
        }
        
            let lPos = SCNVector3Make(0, 0, -0.5)
        let cTrans = currentFrame.camera.transform
            let cMatrix4 = SCNMatrix4(cTrans)
            
            let pMatrix4 = SCNMatrix4MakeTranslation(lPos.x, lPos.y, lPos.z)
            let wTrans = SCNMatrix4Mult(pMatrix4, cMatrix4)
            let wPos = SCNVector3(wTrans.m41, wTrans.m42, wTrans.m43)
            
            renderer.placeBox(pos: wPos)
        // Update button to Stop (red with stop icon)
        scanButton.backgroundColor = UIColor.systemRed
        let stopImage = UIImage(systemName: "stop.fill")
        scanButton.setImage(stopImage, for: .normal)
            tLabel.text = "scanning"
        
        integrationDelegate?.scanViewController(self, didUpdateState: .scanning)
    }
    
    @objc func scanTapped() {
        // Stop button - always stops scanning and exports immediately
        guard state == .scanning, !isExporting else { return }
        
        // CRITICAL: Update renderer state FIRST to stop frame processing
        renderer.state = .viewing
        state = .viewing
        
        // CRITICAL: Notify delegate of state change so coordinator knows we're in viewing state
        integrationDelegate?.scanViewController(self, didUpdateState: .viewing)
        
        // CRITICAL: Pause session immediately to stop frame delivery and prevent ARFrame retention
            session.pause()
        
        // Show loading indicator
        showLoadingIndicator()
        scanButton.isEnabled = false
        tLabel.text = "exporting..."
        
        // Small delay to ensure session is fully paused before export
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self = self else { return }
            
            self.isExporting = true
            
            // Build mesh data on main thread (involves UI operations)
            if self.allVerts.isEmpty {
                // Process texture images on main thread
                for i in 0..<self.renderer.textureCloud.count {
                    let tFrame = self.renderer.textureCloud[i]
                    let img = self.getTextureImage(frame: tFrame.frame)
                    self.textureImgs[i] = img
                }
                // Create scanNode if it doesn't exist (needed for makeTexturedMesh)
                if self.scanNode == nil {
                    self.scanNode = SCNNode()
                    self.scanNode.position = SCNVector3(0,0,0)
                }
                // Build mesh data (this may involve UI, so do on main thread)
                self.makeTexturedMesh()
            }
            
            // Export in background thread (data processing only)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self = self else { return }
                
                print("📤 ScanViewController: Starting export in background thread...")
                print("📤 ScanViewController: exportLatestScan() called, state=\(self.state)")
                
                if let export = self.exportLatestScan() {
                    print("✅ ScanViewController: Export successful")
                    print("   Mesh: \(export.meshURL.path)")
                    print("   Texture: \(export.textureURL?.path ?? "nil")")
                    print("   USDZ: \(export.usdzURL?.path ?? "nil")")
                    
                    // Store the export result for coordinator
                    self.lastExportResult = export
                    DispatchQueue.main.async {
                        self.hideLoadingIndicator()
                        self.isExporting = false
                        // Dismiss and redirect to USDZ viewer (not cancelled - completed export)
                        self.integrationDelegate?.scanViewControllerDidRequestDismiss(self, isCancelled: false)
                    }
                } else {
                    print("❌ ScanViewController: Export failed - no data returned")
                    DispatchQueue.main.async {
                        self.hideLoadingIndicator()
                        self.isExporting = false
                        self.tLabel.text = "export failed"
                        self.scanButton.isEnabled = true
                    }
                }
            }
        }
    }
    
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        
        // save a texture frame by tapping
        // ideally this would be done with a timer, or by moving a certain distance
        if state == .scanning {
            renderer.saveTextureFrame()
        }
    }
    
    
    // displays a sphere in the location where each texture was saved
    func visualizeTextureCloud() {
        
        var textureCloud = renderer.textureCloud
        textureCloud.sort { $0.dist < $1.dist }
        
        for frame in textureCloud {
            
            print(frame.dist)
            
            let sphere = SCNSphere(radius: 0.03)
            let mat = SCNMaterial()
            mat.diffuse.contents = UIColor.blue
            sphere.materials = [mat]
            let frameNode = SCNNode(geometry: sphere)
            frameNode.position = frame.pos
            arView.scene.rootNode.addChildNode(frameNode)
        }
    }
    
    func didSaveFrame(renderer: Renderer) {
        hapty.impactOccurred()
    }
    
    
    
    func makeTexturedMesh() {
        
        let worldMeshes = renderer.worldMeshes
        let textureCloud = renderer.textureCloud
        
        print("texture images: \(textureImgs.count)")
        
        // each 'mesh' is a chunk of the whole scan
        for mesh in worldMeshes {
            
            let aTrans = SCNMatrix4(mesh.transform)
            
            let vertices: ARGeometrySource = mesh.vertices
            let normals: ARGeometrySource = mesh.normals
            let faces: ARGeometryElement = mesh.submesh
            
            var texture: UIImage!
            
            // a face is just a list of three indices, each representing a vertex
            for f in 0..<faces.count {
                
                // check to see if each vertex of the face is inside of our box
                var c = 0
                let face = face(at: f, faces: faces)
                for fv in face {
                    // this is set by the renderer
                    if mesh.inBox[fv] == 1 {
                        c += 1
                    }
                }
                
                guard c == 3 else {continue}
                
                // all verts of the face are in the box, so the triangle is visible
                var fVerts: [SCNVector3] = []
                var fNorms: [SCNVector3] = []
                var tCoords: [vector_float2] = []
                
                // convert each vertex and normal to world coordinates
                // get the texture coordinates
                for fv in face {
                    
                    let vert = vertex(at: UInt32(fv), vertices: vertices)
                    let vTrans = SCNMatrix4MakeTranslation(vert[0], vert[1], vert[2])
                    let wTrans = SCNMatrix4Mult(vTrans, aTrans)
                    let wPos = SCNVector3(wTrans.m41, wTrans.m42, wTrans.m43)
                    fVerts.append(wPos)
                    
                    let norm = normal(at: UInt32(fv), normals: normals)
                    let nTrans = SCNMatrix4MakeTranslation(norm[0], norm[1], norm[2])
                    let wNTrans = SCNMatrix4Mult(nTrans, aTrans)
                    let wNPos = SCNVector3(wNTrans.m41, wTrans.m42, wNTrans.m43)
                    fNorms.append(wNPos)
                    
                    
                    // here's where you would find the frame that best fits
                    // for simplicity, just use the last frame here
                    guard let lastFrame = textureCloud.last else { continue }
                    let tFrame = lastFrame.frame
                    let tCoord = getTextureCoord(frame: tFrame, vert: vert, aTrans: mesh.transform)
                    tCoords.append(tCoord)
                    if let frameTexture = textureImgs[textureCloud.count - 1] {
                        texture = frameTexture
                        self.scanTexture = frameTexture
                    }
                    
                    // visualize the normals if you want
                    if mesh.inBox[fv] == 1 {
                        //let normVis = lineBetweenNodes(positionA: wPos, positionB: wNPos, inScene: arView.scene)
                        //arView.scene.rootNode.addChildNode(normVis)
                    }
                }
                allVerts.append(fVerts)
                allNorms.append(fNorms)
                allTCrds.append(tCoords)
                
                // make a single triangle mesh out each face
                let vertsSource = SCNGeometrySource(vertices: fVerts)
                let normsSource = SCNGeometrySource(normals: fNorms)
                let facesSource = SCNGeometryElement(indices: [UInt32(0), UInt32(1), UInt32(2)], primitiveType: .triangles)
                let textrSource = SCNGeometrySource(textureCoordinates: tCoords)
                let geom = SCNGeometry(sources: [vertsSource, normsSource, textrSource], elements: [facesSource])
                
                // texture it with a saved camera frame
                let mat = SCNMaterial()
                mat.diffuse.contents = texture
                mat.isDoubleSided = false
                geom.materials = [mat]
                let meshNode = SCNNode(geometry: geom)
                
                DispatchQueue.main.async {
                    self.scanNode.addChildNode(meshNode)
                }
            }
        }
    }
    
    
    // takes all the mesh node geometries and recombines into one geometry
    func recombineGeoms() -> SCNNode? {
        
        guard !allVerts.isEmpty else { return nil }
        guard !renderer.textureCloud.isEmpty else { return nil }
        
        for f in 0..<allVerts.count {
            for v in 0..<allVerts[f].count {
                let vert = allVerts[f][v]
                let norm = allNorms[f][v]
                let tCrd = allTCrds[f][v]
                if cVerts.firstIndex(where: { $0.x == vert.x && $0.y == vert.y && $0.z == vert.z}) == nil {
                    cVerts.append(vert)
                    cNorms.append(norm)
                    cTCrds.append(tCrd)
                }
            }
        }
        
        for f in 0..<allVerts.count {
            var fIndices: [UInt32] = []
            for v in 0..<allVerts[f].count {
                let vert = allVerts[f][v]
                if let i = cVerts.firstIndex(where: { $0.x == vert.x && $0.y == vert.y && $0.z == vert.z}) {
                    fIndices.append(UInt32(i))
                }
            }
            nFaces.append(fIndices)
        }
        
        let vertsSource = SCNGeometrySource(vertices: cVerts)
        let normsSource = SCNGeometrySource(normals: cNorms)
        let facesSource = SCNGeometryElement(indices: nFaces.flatMap{$0}, primitiveType: .triangles)
        let textrSource = SCNGeometrySource(textureCoordinates: cTCrds)
        
        let frame = renderer.textureCloud[0].frame
        let texture = getTextureImage(frame: frame)
        
        let geom = SCNGeometry(sources: [vertsSource, normsSource, textrSource], elements: [facesSource])
        let mat = SCNMaterial()
        mat.diffuse.contents = texture
        mat.isDoubleSided = false
        geom.materials = [mat]
        let meshNode = SCNNode(geometry: geom)
        return meshNode
    }
    
    
    func getTextureCoord(frame: ARFrame, vert: SIMD3<Float>, aTrans: simd_float4x4) -> vector_float2 {
        
        // convert vertex to world coordinates
        let cam = frame.camera
        let size = cam.imageResolution
        let vertex4 = vector_float4(vert.x, vert.y, vert.z, 1)
        let world_vertex4 = simd_mul(aTrans, vertex4)
        let world_vector3 = simd_float3(x: world_vertex4.x, y: world_vertex4.y, z: world_vertex4.z)
        
        // project the point into the camera image to get u,v
        let pt = cam.projectPoint(world_vector3,
            orientation: .portrait,
            viewportSize: CGSize(
                width: CGFloat(size.height),
                height: CGFloat(size.width)))
        let v = 1.0 - Float(pt.x) / Float(size.height)
        let u = Float(pt.y) / Float(size.width)
        
        let tCoord = vector_float2(u, v)
        
        return tCoord
    }
    
    
    func getTextureCoords(frame: ARFrame, vertices: ARGeometrySource, aTrans: simd_float4x4) -> [vector_float2] {
        
        var tCoords: [vector_float2] = []
        
        for v in 0..<vertices.count {
            let vert = vertex(at: UInt32(v), vertices: vertices)
            let tCoord = getTextureCoord(frame: frame, vert: vert, aTrans: aTrans)
            
            tCoords.append(tCoord)
        }
        
        return tCoords
    }
    
    
    // save mesh and texture
    func exportMesh(geom: SCNGeometry, name: String, textureURL: URL?) {
        
        let path = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0]
        let asset = MDLAsset()
        let mesh = MDLMesh(scnGeometry: geom)
        
        // Ensure texture is properly referenced in MDL material
        // (SCNMaterial -> MDLMesh conversion might not preserve texture URL)
        if let textureURL = textureURL, let submeshes = mesh.submeshes {
            let material = MDLMaterial(name: "material_0", scatteringFunction: MDLScatteringFunction())
            let property = MDLMaterialProperty(name: "baseColor", semantic: .baseColor, url: textureURL)
            material.setProperty(property)
            
            // Assign material to all submeshes
            for i in 0..<submeshes.count {
                if let submesh = submeshes[i] as? MDLSubmesh {
                    submesh.material = material
                }
            }
        }
        
        asset.add(mesh)
        
        do {
            // ModelIO automatically generates OBJ and MTL files
            let objURL = URL(fileURLWithPath: path + "/\(name)" + ".obj")
            try asset.export(to: objURL)
            print("✅ Mesh with name '\(name)' exported")
            
            // Verify MTL was generated and update texture reference if needed
            let mtlURL = objURL.deletingPathExtension().appendingPathExtension("mtl")
            if FileManager.default.fileExists(atPath: mtlURL.path), let textureURL = textureURL {
                // Ensure MTL references the texture PNG
                updateMTLTextureReference(mtlURL: mtlURL, textureFileName: textureURL.lastPathComponent)
            }
        } catch {
            print("❌ Can't write mesh to url: \(error)")
        }
    }
    
    private func updateMTLTextureReference(mtlURL: URL, textureFileName: String) {
        do {
            var mtlContent = try String(contentsOf: mtlURL, encoding: .utf8)
            
            // Only update if texture reference is missing
            if !mtlContent.contains("map_Kd") && !mtlContent.contains("map_Ka") {
                // Find material definition and add texture reference
                if let materialRange = mtlContent.range(of: "newmtl") {
                    let insertIndex = mtlContent.index(materialRange.upperBound, offsetBy: 1)
                    if let nextLineRange = mtlContent.range(of: "\n", range: insertIndex..<mtlContent.endIndex) {
                        let textureLine = "\nmap_Ka \(textureFileName)\nmap_Kd \(textureFileName)"
                        mtlContent.insert(contentsOf: textureLine, at: nextLineRange.upperBound)
                        try mtlContent.write(to: mtlURL, atomically: true, encoding: .utf8)
                        print("✅ Updated MTL file with texture reference: \(textureFileName)")
                    }
                }
            } else {
                print("✅ MTL file already has texture reference")
            }
        } catch {
            print("⚠️ Could not update MTL file: \(error)")
        }
    }
    
    
    func exportLatestScan() -> (meshURL: URL, textureURL: URL?, usdzURL: URL?)? {
        // Allow export from .viewing state (after Stop is clicked)
        guard state == .viewing else {
            print("❌ exportLatestScan: State is not .viewing (current: \(state))")
            return nil
        }
        
        print("📤 ScanViewController: Recombining geometries...")
        guard let meshNode = recombineGeoms(), let geometry = meshNode.geometry else {
            print("❌ ScanViewController: Failed to recombine geometries")
            print("   allVerts count: \(allVerts.count)")
            print("   renderer.textureCloud count: \(renderer.textureCloud.count)")
            return nil
        }
        
        let timestamp = Int(Date().timeIntervalSince1970)
        let exportName = "metal_scan_\(timestamp)"
        let documentsPath = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0]
        
        // Save texture first (needed for MTL file)
        var textureURL: URL?
        if scanTexture == nil, let fallbackTexture = textureImgs.values.first {
            scanTexture = fallbackTexture
        }
        if let textureImage = scanTexture, let data = textureImage.pngData() {
            let texturePath = "\(documentsPath)/\(exportName).png"
            do {
                try data.write(to: URL(fileURLWithPath: texturePath))
                textureURL = URL(fileURLWithPath: texturePath)
                print("✅ Texture saved: \(texturePath)")
            } catch {
                print("❌ Failed to write texture image: \(error)")
            }
        }
        
        // Export mesh with texture reference (will generate OBJ and MTL)
        exportMesh(geom: geometry, name: exportName, textureURL: textureURL)
        
        let meshURL = URL(fileURLWithPath: "\(documentsPath)/\(exportName).obj")
        let mtlURL = URL(fileURLWithPath: "\(documentsPath)/\(exportName).mtl")
        
        // Verify files exist
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: meshURL.path) {
            print("✅ OBJ file exists: \(meshURL.path)")
        } else {
            print("❌ OBJ file not found: \(meshURL.path)")
        }
        if fileManager.fileExists(atPath: mtlURL.path) {
            print("✅ MTL file exists: \(mtlURL.path)")
        } else {
            print("⚠️ MTL file not found: \(mtlURL.path)")
        }
        
        var usdzURL: URL?
        if #available(iOS 12.0, *) {
            print("📤 ScanViewController: Creating USDZ...")
            let scene = SCNScene()
            let exportNode = meshNode.clone()
            exportNode.position = SCNVector3Zero
            scene.rootNode.addChildNode(exportNode)
            let url = URL(fileURLWithPath: "\(documentsPath)/\(exportName).usdz")
            do {
                try scene.write(to: url, options: nil, delegate: nil, progressHandler: nil)
                usdzURL = url
                print("✅ ScanViewController: USDZ exported successfully: \(url.path)")
            } catch {
                print("❌ Failed to export USDZ: \(error)")
            }
        } else {
            print("⚠️ ScanViewController: iOS 12.0+ required for USDZ export")
        }
        
        print("✅ ScanViewController: Export complete - mesh: \(meshURL.path), texture: \(textureURL?.path ?? "nil"), usdz: \(usdzURL?.path ?? "nil")")
        return (meshURL, textureURL, usdzURL)
    }
    
    
    // load mesh and texture
    func loadMesh(name: String) -> SCNGeometry? {
        
        let path = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0]
        let url = URL(fileURLWithPath: path + "/\(name)" + ".obj")
        let asset = MDLAsset(url: url)
        if let mesh = asset.object(at: 0) as? MDLMesh {
            let geom = SCNGeometry(mdlMesh: mesh)
            
            // you'll need this too if you want to texture it
            let texture = defaults.value(forKey: "scan_texture_\(name)")
            return geom
        } else {
            return nil
        }
    }
    
    
    
    func setupScanView() {
        
        arView = ARSCNView(frame: view.frame)
        arView.delegate = self
        arView.autoenablesDefaultLighting = false
        arBounds = arView.bounds
        
        sConfig = ARWorldTrackingConfiguration()
        if #available(iOS 13.4, *) {
            sConfig.sceneReconstruction = .mesh
        }
        sConfig.planeDetection = [.horizontal, .vertical]
        arView.session.run(sConfig, options: [])
        view.addSubview(arView)
        
        view.bringSubviewToFront(scanButton)
        if let closeButton = closeButton {
            view.bringSubviewToFront(closeButton)
        }
        
        scanNode = SCNNode()
        scanNode.position = SCNVector3(0,0,0)
        arView.scene.rootNode.addChildNode(scanNode)
        
        for i in 0..<renderer.textureCloud.count {
            let tFrame = renderer.textureCloud[i]
            let img = getTextureImage(frame: tFrame.frame)
            textureImgs[i] = img
        }
        
        //visualizeTextureCloud()
        makeTexturedMesh()
    }
    
    
    
    func setupControls() {
        
        let tlWidth = view.frame.width * 0.88
        let tlHeight = tlWidth * 0.18
        let tlX = view.frame.width * 0.5 - (tlWidth / 2)
        let tlY = view.frame.height * 0.14
        let tlRect = CGRect(x: tlX, y: tlY, width: tlWidth, height: tlHeight)
        tLabel = UILabel(frame: tlRect)
        tLabel.font = UIFont(name: "Avenir", size: 18)
        tLabel.textAlignment = .center
        tLabel.adjustsFontSizeToFitWidth = true
        tLabel.textColor = UIColor.lightGray
        tLabel.text = "scanning"
        view.addSubview(tLabel)
        
        
        // Round circle button with icons (like Normal Mode)
        let bWidth: CGFloat = 80
        let bHeight: CGFloat = 80
        let bX = view.frame.width * 0.5 - (bWidth / 2)
        let bY = view.frame.height * 0.9
        let bRect = CGRect(x: bX, y: bY, width: bWidth, height: bHeight)
        scanButton = UIButton(frame: bRect)
        scanButton.alpha = 1.0
        scanButton.isEnabled = true
        scanButton.layer.cornerRadius = bHeight / 2
        scanButton.backgroundColor = UIColor.systemRed // Red for Stop button (auto-starts)
        scanButton.layer.borderWidth = 2.0
        scanButton.layer.borderColor = UIColor.white.cgColor
        scanButton.layer.shadowColor = UIColor.black.cgColor
        scanButton.layer.shadowOffset = CGSize(width: 0, height: 2)
        scanButton.layer.shadowRadius = 4
        scanButton.layer.shadowOpacity = 0.3
        
        // Set stop icon (scanning starts automatically)
        let stopImage = UIImage(systemName: "stop.fill")
        scanButton.setImage(stopImage, for: .normal)
        scanButton.tintColor = UIColor.white
        scanButton.imageView?.contentMode = .scaleAspectFit
        scanButton.imageEdgeInsets = UIEdgeInsets(top: 0, left: 4, bottom: 0, right: 0) // Slight offset for play icon
        scanButton.contentVerticalAlignment = .center
        scanButton.contentHorizontalAlignment = .center
        
        scanButton.addTarget(self, action: #selector(scanTapped), for: .touchUpInside)
        view.addSubview(scanButton)
        
        hapty = UIImpactFeedbackGenerator(style: .medium)
    }

    private func setupIntegrationControls() {
        guard integrationDelegate != nil else { return }
        let button = UIButton(type: .system)
        button.setTitle("Close", for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        button.layer.cornerRadius = 18
        button.contentEdgeInsets = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(closeButtonTapped), for: .touchUpInside)
        view.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            button.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16)
        ])
        view.bringSubviewToFront(button)
        closeButton = button
    }

    @objc private func closeButtonTapped() {
        // Close button always cancels without exporting
        // Pass a flag to indicate this is a cancel action
        integrationDelegate?.scanViewControllerDidRequestDismiss(self, isCancelled: true)
    }
    
    private func showLoadingIndicator() {
        // Remove existing indicator if any
        hideLoadingIndicator()
        
        // Create semi-transparent overlay
        let overlay = UIView(frame: view.bounds)
        overlay.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        overlay.alpha = 0
        view.addSubview(overlay)
        
        // Create activity indicator
        let indicator = UIActivityIndicatorView(style: .large)
        indicator.color = .white
        indicator.center = overlay.center
        indicator.startAnimating()
        overlay.addSubview(indicator)
        
        // Animate in
        UIView.animate(withDuration: 0.3) {
            overlay.alpha = 1.0
        }
        
        loadingOverlay = overlay
        view.bringSubviewToFront(scanButton)
        if let closeButton = closeButton {
            view.bringSubviewToFront(closeButton)
        }
    }
    
    private func hideLoadingIndicator() {
        if let overlay = loadingOverlay {
            UIView.animate(withDuration: 0.3, animations: {
                overlay.alpha = 0
            }) { _ in
                overlay.removeFromSuperview()
            }
            loadingOverlay = nil
        }
    }

    // MARK: - MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        print("drawable size: \(size)")
    }

    func draw(in view: MTKView) {
        renderer.update()
    }
    
    override var prefersHomeIndicatorAutoHidden: Bool {return true}
    override var prefersStatusBarHidden: Bool {return true}
}


extension CGImage {
    
  public static func create(pixelBuffer: CVPixelBuffer) -> CGImage? {
    var cgImage: CGImage?
    VTCreateCGImageFromCVPixelBuffer(pixelBuffer, options: nil, imageOut: &cgImage)
    return cgImage
  }
}

extension Dictionary where Value: Comparable {
    var sortedByValue: [(Key, Value)] { return Array(self).sorted { $0.1 < $1.1} }
}
extension Dictionary where Key: Comparable {
    var sortedByKey: [(Key, Value)] { return Array(self).sorted { $0.0 < $1.0 } }
}

extension CaseIterable where Self: Equatable {
    func next() -> Self {
        let all = Self.allCases
        let idx = all.firstIndex(of: self)!
        let next = all.index(after: idx)
        return all[next == all.endIndex ? all.startIndex : next]
    }
}
