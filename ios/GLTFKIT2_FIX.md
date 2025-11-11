# Fix GLTFKit2 Duplicate Framework Error

## The Problem
```
Multiple commands produce 'GLTFSceneKit.framework'
```

## Solution

### Option 1: Remove and Re-add GLTFKit2 Package (Recommended)

1. In Xcode, open `ios/Runner.xcworkspace`

2. Remove GLTFKit2:
   - Select **Runner** project
   - Select **Runner** target
   - Go to **General** tab → **Frameworks, Libraries, and Embedded Content**
   - Find `GLTFKit2` and `GLTFSceneKit`
   - Click **-** to remove them

3. Remove Package Reference:
   - Go to **Package Dependencies** section
   - Right-click `GLTFKit2` → **Remove Package**
   - Confirm removal

4. Clean Build:
   - Press `Shift + Cmd + K` (Product → Clean Build Folder)

5. Re-add GLTFKit2:
   - **File → Add Packages...**
   - Enter: `https://github.com/warrenm/GLTFKit2.git`
   - Click **Add Package**
   - Select **Runner** target
   - Make sure you select BOTH:
     - ✅ GLTFKit2
     - ✅ GLTFSceneKit
   - Click **Add Package**

6. Build again

### Option 2: Use USDZ Instead (Simpler)

Since GLTFKit2 is causing issues, you can use the working USDZ export instead:

1. In `AppDelegate.swift`, uncomment lines 14-15:
   ```swift
   // import GLTFKit2
   // import GLTFSceneKit
   ```

2. The app will automatically use USDZ export
3. USDZ works well on iOS and Flutter

### Option 3: Build in Release Mode

Sometimes this error only happens in Debug mode:

```bash
flutter build ios --release --no-codesign
```

