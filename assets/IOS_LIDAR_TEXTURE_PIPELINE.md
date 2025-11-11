## iOS LiDAR & Texture Pipeline

### Overview
- Native implementation lives in `ios/Runner/AppDelegate.swift` and `ios/Runner/MeshTextureBaker.swift`.
- Flutter communicates over the channels `ar_measurement/unique_glb_export_2025` (method) and `lidar_scanner_events` (event).
- Export pipeline produces photorealistic USDZ models with embedded texture atlases.
- The `MeshTextureBaker` module handles Metal-backed texture synthesis, UV baking, and ModelIO USDZ export.

### Flutter ↔︎ Native Bridge (AppDelegate)
- **Method Registration**: `registerLiDARMethodChannel` wires up the method channel once the `FlutterViewController` is available.
- **Entry Points**: `handleLiDARScanCall` responds to Flutter invocations including `startScan`, `stopAndExport`, `stopScan`, and diagnostics methods (`test`, etc.).
- **Capability Queries**: `getIOSCapabilities` aggregates LiDAR, TrueDepth, RoomPlan, and model/OS metadata for the Flutter layer.
- **Material Channel**: `handleMaterialCustomizationCall` (registered on `ar_measurement/material_customization`) enables texture swapping for platform views.

### LiDAR Scanning Lifecycle (`LidarScannerViewController`)
- **Session Setup**: `startSession` configures `ARWorldTrackingConfiguration` with `.mesh` reconstruction and `.sceneDepth` semantics when available; `stopSession` pauses and clears state.
- **Anchor Management**: `session(_:didAdd:)` and `session(_:didUpdate:)` append or refresh `ARMeshAnchor` instances while updating debugging UI.
- **Frame Capture**: `session(_:didUpdate:)` throttles frame sampling (~0.3 s), captures `UIImage` frames plus camera matrices, and filters by camera heading to guarantee diverse viewpoints.
- **User Interface**: On `startScan`, the controller is presented fullscreen with guidance overlays; `closeTapped` cancels scanning via UI.
- **Export Trigger**: `stopAndBake` orchestrates asset generation. It now delegates directly to the USDZ exporters (`MeshTextureBaker` or `exportSceneKitUSDZ()`).

### Texture Acquisition & UV Mapping
- **Captured Frame Storage**: `capturedFrameSamples` stores tuples `(transform, intrinsics, BGRA pixel buffer, sceneDepthMap?, timestamp)` for projection-quality sampling, while `capturedFrameData` retains legacy `UIImage` copies for UI/debug.
- **Projection Helpers**:
  - CPU-side helpers (`uvForWorldPosition`, `projectWorldToPixel`) apply ARKit intrinsics to real pixel dimensions and honour depth-occlusion from `sceneDepth`.
  - `projectVertexToImageSpace` + `colorFromPixelBuffer` enable per-vertex sampling directly from the BGRA buffers without repeated conversions.
- **Vertex Color Synthesis**: `buildVertexColorMap` and `buildVertexColorsAndUVs` can leverage the same projection helpers to produce weighted averages favouring close, front-facing samples.
- **Fallback Texture Baking**: `createBakedTextureAtlas` composites capture frames into a neutral canvas when UV-driven baking is unavailable.

### MeshTextureBaker Responsibilities (`MeshTextureBaker.swift`)
- **Public API**: `exportUSDZ(anchors:frames:outputURL:)` accepts ARKit mesh anchors and captured frame data from Flutter, then delegates to `exportPhotorealisticUSDZ`.
- **Mesh Consolidation**: `mergeMeshAnchors` merges all anchors into a single vertex/index buffer in world coordinates.
- **UV Generation**: `generatePackedTriangleUVs` creates non-overlapping triangle charts packed into the atlas as a fallback when camera-based UVs are unavailable.
- **Texture Baking**:
  - `bakePhotorealisticTexture` rasterizes per-triangle colors into a 4096×4096 atlas using camera projections with adaptive weighting.
  - `sampleColorFromFrames` applies simulated pinhole projection (intrinsics + transform), BGRA sampling, Gaussian weighting, and heuristics for low coverage.
  - Post-process steps include hole filling, gamma correction, saturation boost, and morphological dilation (`dilateTexture`).
- **USDZ Export**: `exportToUSDZ` converts merged mesh data to ModelIO buffers, assigns PBR materials, embeds the generated texture through `MDLMaterialProperty(url:)`, and writes to USDZ with texture files cleaned up afterward.

### Export Flow (`handleStopAndExport`)
1. Collect anchors and frame metadata from the active `LidarScannerViewController`.
2. Invoke `MeshTextureBaker.exportUSDZ`; if successful, dismiss UI and return the USDZ path to Flutter.
3. On failure, fall back to `stopAndBake()` which uses the SceneKit-based USDZ exporter.

### Materials, Textures, and MTL Integration
- Textures are embedded PNG atlases produced by the baking process; ModelIO handles referencing them in the USDZ package.
- Metal is utilized implicitly via `MTLCreateSystemDefaultDevice` and `MTKMeshBufferAllocator` to allocate GPU-backed buffers for ModelIO meshes and conversions.
- Custom materials can be injected through the Flutter material channel or by editing the PBR properties (`roughness`, `metallic`, etc.) inside `exportToUSDZ`.

### Debugging & Diagnostics
- Extensive console logging (prefixed with emoji markers) details session status, frame sampling quality, projection coverage, and export success.
- Texture baking stores optional debug atlases under `Documents/LiDAR_Exports/atlas_debug_<timestamp>.png`.
- Temporary files and exports reside in `Documents/LiDAR_Exports`, easing access via Finder or Xcode devices window.

### Extension Points
- Swap UV generation in `MeshTextureBaker` with camera-derived UVs from `buildVertexColorsAndUVs` by plumbing UV arrays into the baker.
- Consider re-enabling GLTFKit2 (`GLTFKIT2_SETUP.md`) only if a future cross-platform format is required.
- Integrate RoomPlan by gating the LiDAR pipeline with `checkRoomPlanAvailability` results.
- Adjust `frameCollectionInterval` / `maxFramesToCapture` to balance texture fidelity versus capture time.

