#!/bin/bash

# Script to extract the RoomPlan debug JSON from the iPad
# This retrieves the roomplan_debug.json file that was saved during scanning

APP_ID="com.example.arMeasurement"
DEVICE_ID="00008132-001C20DC1463801C"

echo "📱 Extracting RoomPlan debug JSON from iPad..."
echo ""

# Get the app's container path
CONTAINER_PATH=$(xcrun simctl get_app_container $DEVICE_ID $APP_ID data 2>/dev/null)

if [ $? -ne 0 ]; then
    echo "⚠️  Could not find app container. Trying alternative method..."
    
    # Try using ideviceinstaller for physical device
    if command -v ideviceinstaller &> /dev/null; then
        echo "Using ideviceinstaller to access device..."
        # This requires libimobiledevice to be installed
        # Install with: brew install libimobiledevice
        
        echo ""
        echo "Please retrieve the file manually using one of these methods:"
        echo ""
        echo "Method 1: Using Xcode"
        echo "  1. Open Xcode"
        echo "  2. Go to Window → Devices and Simulators"
        echo "  3. Select your iPad"
        echo "  4. Find 'AR Measurement' app"
        echo "  5. Download Container"
        echo "  6. Look for: Documents/roomplan_debug.json"
        echo ""
        echo "Method 2: Using iTunes/Finder"
        echo "  1. Connect iPad to Mac"
        echo "  2. Open Finder (macOS Catalina+) or iTunes"
        echo "  3. Select your iPad"
        echo "  4. Go to Files section"
        echo "  5. Find AR Measurement app"
        echo "  6. Look for roomplan_debug.json"
        echo ""
    else
        echo "Error: Cannot access device files"
        echo "Please use Xcode to download the app container"
    fi
    exit 1
fi

echo "✅ Found app container at: $CONTAINER_PATH"
echo ""

# Look for the debug JSON file
DEBUG_FILE="$CONTAINER_PATH/Documents/roomplan_debug.json"

if [ -f "$DEBUG_FILE" ]; then
    # Copy to current directory
    cp "$DEBUG_FILE" "./roomplan_debug.json"
    echo "✅ Success! JSON file copied to: $(pwd)/roomplan_debug.json"
    echo ""
    echo "File size: $(wc -c < "$DEBUG_FILE") bytes"
    echo ""
    echo "You can now view the file with:"
    echo "  cat roomplan_debug.json | jq ."
    echo "  or"
    echo "  code roomplan_debug.json"
else
    echo "❌ Debug JSON file not found at: $DEBUG_FILE"
    echo ""
    echo "Please run a RoomPlan scan first, then try again."
    echo "The file will be created automatically during scanning."
fi

