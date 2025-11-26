# ZIPFoundation Module Error - Fix Instructions

## Issue
Error: `No such module 'ZIPFoundation'` in LiDARRoomScan files

## Solution Applied
✅ Added ZIPFoundation to Podfile
✅ Ran `pod install` - ZIPFoundation (0.9.20) is now installed

## Additional Steps Required in Xcode

### Option 1: Clean and Rebuild (Try This First)
1. In Xcode, go to **Product** → **Clean Build Folder** (Shift+Cmd+K)
2. Close Xcode
3. Run `cd ios && pod install` again
4. Open Xcode workspace (not project): `open ios/Runner.xcworkspace`
5. Build the project (Cmd+B)

### Option 2: Verify Framework Linking
1. Open `ios/Runner.xcworkspace` in Xcode (NOT .xcodeproj)
2. Select the **Runner** target
3. Go to **Build Phases** tab
4. Expand **Link Binary With Libraries**
5. Verify `ZIPFoundation.framework` is listed
6. If not, click **+** and add it

### Option 3: Check Framework Search Paths
1. Select **Runner** target
2. Go to **Build Settings** tab
3. Search for "Framework Search Paths"
4. Verify `$(inherited)` and Pods paths are included
5. If missing, add: `$(inherited)` and `"${PODS_ROOT}/ZIPFoundation"`

### Option 4: Verify Pod Configuration
1. Check that `ios/Podfile` contains:
   ```ruby
   pod 'ZIPFoundation', '~> 0.9'
   ```
2. If not, add it and run `pod install` again

### Option 5: Remove Swift Package Manager ZIPFoundation (if conflicting)
If ZIPFoundation is also added via Swift Package Manager and causing conflicts:
1. In Xcode, go to **File** → **Add Packages...**
2. Check if ZIPFoundation is listed
3. If it is, you can remove it (SPM version) and use CocoaPods version instead

## Verification
After applying fixes, the import should work:
```swift
import ZIPFoundation
```

## Files Using ZIPFoundation
- `RoomScannerController.swift`
- `RoomScannerController+Export.swift`
- `ScanPipeline/ZipExporter.swift`

All these files need ZIPFoundation to compile successfully.

