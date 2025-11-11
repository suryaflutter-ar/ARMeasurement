# GLTFKit2 Setup Instructions

> **Legacy Note:** As of November 2025 the project exports USDZ only. The instructions below are kept for reference in case GLB support is reintroduced.

## ✅ What Was Previously Added

Historically the project included GLTFKit2-based GLB export functionality in `AppDelegate.swift`:

- Added `import GLTFKit2` (line 13)
- Added `exportGLBUsingGLTFKit2()` function
- Added `exportSceneToGLBUsingGLTFKit2()` function  
- Updated `exportGLB()` to try GLTFKit2 first, with USDZ fallback

## 📦 To Complete the Setup

### Step 1: Add GLTFKit2 Swift Package in Xcode

1. Open your project in Xcode:
   ```bash
   open ios/Runner.xcworkspace
   ```

2. In Xcode:
   - Go to **File → Add Packages...**
   - Enter: `https://github.com/warrenm/GLTFKit2.git`
   - Click **Add Package**
   - Make sure **Runner** target is selected
   - Click **Add Package** again

3. Wait for Xcode to resolve the package (may take 1-2 minutes)

### Step 2: Build and Run

After adding the package:

```bash
flutter build ios --no-codesign --debug
```

### Step 3: Test on iPad

1. Run the app on your iPad
2. Perform a LiDAR scan
3. Press Stop

You should see either:
- `✅ GLB export successful using GLTFKit2` → Real GLB file with geometry
- `⚠️ GLTFKit2 export failed, trying USDZ fallback` → Falls back to USDZ

## 🎯 What You'll Get

With GLTFKit2 working:
- **Real `.glb` files** (not USDZ)
- **Universal compatibility** (iOS, Android, Web)
- **Works with `model_viewer_plus`**
- **Proper materials and textures**

## 📝 Note

Until you add the GLTFKit2 package, the app will fall back to USDZ export automatically, so it will still work - just without the cross-platform GLB format.

