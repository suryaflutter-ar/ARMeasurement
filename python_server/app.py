#!/usr/bin/env python3
"""
AR House Measurement - Photo Processing Server

This server processes photos captured by the Flutter app and returns
floor plan data. This is a basic example that returns mock data.

For production use, implement actual computer vision algorithms:
- Edge detection for walls
- Corner detection for room boundaries  
- Object detection for doors/windows
- Structure from Motion (SfM) for 3D reconstruction
"""

from flask import Flask, request, jsonify
from flask_cors import CORS
import cv2
import numpy as np
from datetime import datetime
import os
import json
import logging
import time

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = Flask(__name__)
CORS(app)  # Enable CORS for Flutter app

# Configuration
UPLOAD_FOLDER = 'uploads'
MAX_PHOTOS = 20
ALLOWED_EXTENSIONS = {'png', 'jpg', 'jpeg'}

# Create upload directory
os.makedirs(UPLOAD_FOLDER, exist_ok=True)

def allowed_file(filename):
    return '.' in filename and filename.rsplit('.', 1)[1].lower() in ALLOWED_EXTENSIONS

@app.route('/health', methods=['GET'])
def health_check():
    """Health check endpoint"""
    return jsonify({
        'status': 'healthy',
        'timestamp': datetime.now().isoformat(),
        'version': '1.0.0',
        'service': 'AR House Measurement Photo Processing'
    })

@app.route('/api/info', methods=['GET'])
def server_info():
    """Get server information"""
    return jsonify({
        'name': 'AR House Measurement Server',
        'version': '1.0.0',
        'supported_formats': list(ALLOWED_EXTENSIONS),
        'max_photos': MAX_PHOTOS,
        'features': [
            'photo_processing',
            'floor_plan_generation',
            'room_detection',
            'measurement_extraction'
        ]
    })

@app.route('/api/supported-formats', methods=['GET'])
def supported_formats():
    """Get supported image formats"""
    return jsonify({
        'formats': list(ALLOWED_EXTENSIONS)
    })

@app.route('/api/process-photos', methods=['POST'])
def process_photos():
    """Process uploaded photos to generate floor plan"""
    start_time = time.time()
    
    try:
        # Get form data
        session_id = request.form.get('session_id')
        photo_count = request.form.get('photo_count', 0, type=int)
        metadata_str = request.form.get('metadata', '{}')
        
        logger.info(f"Processing session {session_id} with {photo_count} photos")
        
        # Parse metadata
        try:
            metadata = json.loads(metadata_str)
        except:
            metadata = {}
        
        # Get uploaded photos
        photos = request.files.getlist('photos')
        
        if not photos:
            return jsonify({
                'success': False,
                'error': 'No photos provided'
            }), 400
            
        if len(photos) > MAX_PHOTOS:
            return jsonify({
                'success': False,
                'error': f'Too many photos. Maximum allowed: {MAX_PHOTOS}'
            }), 400
        
        # Validate file types
        for photo in photos:
            if not allowed_file(photo.filename):
                return jsonify({
                    'success': False,
                    'error': f'Invalid file type: {photo.filename}'
                }), 400
        
        # Save uploaded photos
        photo_paths = []
        session_dir = os.path.join(UPLOAD_FOLDER, session_id)
        os.makedirs(session_dir, exist_ok=True)
        
        for i, photo in enumerate(photos):
            if photo.filename:
                filename = f'photo_{i+1}_{photo.filename}'
                photo_path = os.path.join(session_dir, filename)
                photo.save(photo_path)
                photo_paths.append(photo_path)
        
        logger.info(f"Saved {len(photo_paths)} photos for session {session_id}")
        
        # Process photos to generate floor plan
        floor_plan = process_photos_to_floor_plan(photo_paths, session_id, metadata)
        
        processing_time = time.time() - start_time
        
        return jsonify({
            'success': True,
            'floor_plan': floor_plan,
            'processing_time': round(processing_time, 2),
            'debug_info': {
                'photos_processed': len(photo_paths),
                'session_id': session_id,
                'algorithm': 'mock_cv_v1',
                'metadata': metadata
            }
        })
        
    except Exception as e:
        logger.error(f"Error processing photos: {str(e)}")
        return jsonify({
            'success': False,
            'error': str(e),
            'processing_time': time.time() - start_time
        }), 500

def process_photos_to_floor_plan(photo_paths, session_id, metadata):
    """
    Process uploaded photos to generate floor plan data.
    
    This is a simplified mock implementation.
    In production, you would implement:
    1. Image preprocessing and enhancement
    2. Feature extraction and matching
    3. Structure from Motion (SfM)
    4. 3D reconstruction
    5. Room boundary detection
    6. Object detection (doors, windows)
    7. Floor plan generation
    """
    
    photo_count = len(photo_paths)
    logger.info(f"Processing {photo_count} photos...")

    # Lightweight sanity checks on image count – this does NOT reject requests,
    # but it helps you tune the capture heuristics on device.
    if photo_count < 50:
        logger.warning("Photo count is quite low for reliable reconstruction (< 50).")
    elif photo_count > 400:
        logger.warning("Photo count is very high (> 400). Capture may contain duplicates or long paths.")
    
    # Simulate processing time
    time.sleep(1)
    
    # Analyze photos (mock implementation)
    room_analysis = analyze_photos(photo_paths)
    
    # Generate floor plan structure
    floor_plan = {
        'id': session_id,
        'name': f'Floor Plan {datetime.now().strftime("%Y-%m-%d %H:%M")}',
        'rooms': [
            generate_room_from_analysis(room_analysis, session_id)
        ],
        'totalArea': room_analysis['estimated_area'],
        'createdAt': datetime.now().isoformat(),
        'updatedAt': datetime.now().isoformat(),
        'source': 'photoProcessing',
        'metadata': {
            'photo_count': photo_count,
            'analysis': room_analysis
        }
    }
    
    logger.info(f"Generated floor plan with {len(floor_plan['rooms'])} rooms")
    
    return floor_plan

def analyze_photos(photo_paths):
    """
    Analyze photos to extract room information.
    This is a mock implementation that returns example data.
    """
    
    # In a real implementation, you would:
    # 1. Load and preprocess images
    # 2. Extract features (corners, edges, keypoints)
    # 3. Match features between images
    # 4. Estimate camera poses
    # 5. Reconstruct 3D structure
    # 6. Detect room boundaries
    # 7. Identify doors and windows
    
    # Mock analysis results
    analysis = {
        'estimated_area': 25.5,
        'estimated_perimeter': 20.4,
        'room_type': 'living_room',
        'detected_features': {
            'walls': 4,
            'doors': 1,
            'windows': 2,
            'corners': 4
        },
        'confidence': 0.85,
        'dimensions': {
            'width': 5.0,
            'length': 5.1,
            'height': 2.7
        }
    }
    
    return analysis

def generate_room_from_analysis(analysis, session_id):
    """Generate room data structure from analysis results"""
    
    # Calculate wall positions based on estimated dimensions
    width = analysis['dimensions']['width']
    length = analysis['dimensions']['length']
    height = analysis['dimensions']['height']
    
    # Generate wall measurement points (rectangular room)
    walls = [
        create_measurement_point(
            f'wall_1_{session_id}',
            -width/2, 0.0, -length/2,
            'North Wall',
            'MeasurementType.wall'
        ),
        create_measurement_point(
            f'wall_2_{session_id}',
            width/2, 0.0, -length/2,
            'East Wall',
            'MeasurementType.wall'
        ),
        create_measurement_point(
            f'wall_3_{session_id}',
            width/2, 0.0, length/2,
            'South Wall',
            'MeasurementType.wall'
        ),
        create_measurement_point(
            f'wall_4_{session_id}',
            -width/2, 0.0, length/2,
            'West Wall',
            'MeasurementType.wall'
        )
    ]
    
    # Generate doors and windows based on detected features
    doors = []
    if analysis['detected_features']['doors'] > 0:
        doors.append(create_measurement_point(
            f'door_1_{session_id}',
            0.0, 0.0, -length/2,
            'Main Door',
            'MeasurementType.door'
        ))
    
    windows = []
    for i in range(analysis['detected_features']['windows']):
        windows.append(create_measurement_point(
            f'window_{i+1}_{session_id}',
            width/2 if i % 2 == 0 else -width/2,
            height/2,
            0.0,
            f'Window {i+1}',
            'MeasurementType.window'
        ))
    
    return {
        'id': f'room_1_{session_id}',
        'name': analysis['room_type'].replace('_', ' ').title(),
        'walls': walls,
        'doors': doors,
        'windows': windows,
        'area': analysis['estimated_area'],
        'perimeter': analysis['estimated_perimeter'],
        'center': {'x': 0.0, 'y': 0.0},
        'createdAt': datetime.now().isoformat(),
        'updatedAt': datetime.now().isoformat()
    }

def create_measurement_point(point_id, x, y, z, label, point_type):
    """Create a measurement point data structure"""
    return {
        'id': point_id,
        'position': {
            'x': float(x),
            'y': float(y),
            'z': float(z)
        },
        'timestamp': datetime.now().isoformat(),
        'label': label,
        'type': point_type
    }

@app.route('/api/status/<session_id>', methods=['GET'])
def get_processing_status(session_id):
    """Get processing status for a session"""
    # In a real implementation, you would track processing status
    return jsonify({
        'session_id': session_id,
        'status': 'completed',
        'progress': 100,
        'message': 'Processing completed successfully'
    })

@app.route('/api/merge-results', methods=['POST'])
def merge_results():
    """Merge multiple processing results (for batch processing)"""
    try:
        data = request.get_json()
        session_id = data.get('session_id')
        results = data.get('results', [])
        
        # Simple merge - combine all rooms from all results
        merged_rooms = []
        total_area = 0
        
        for result in results:
            if result.get('success') and result.get('floorPlan'):
                floor_plan = result['floorPlan']
                merged_rooms.extend(floor_plan.get('rooms', []))
                total_area += floor_plan.get('totalArea', 0)
        
        merged_floor_plan = {
            'id': session_id,
            'name': f'Merged Floor Plan {datetime.now().strftime("%Y-%m-%d %H:%M")}',
            'rooms': merged_rooms,
            'totalArea': total_area,
            'createdAt': datetime.now().isoformat(),
            'updatedAt': datetime.now().isoformat(),
            'source': 'photoProcessing'
        }
        
        return jsonify({
            'success': True,
            'floor_plan': merged_floor_plan,
            'processing_time': 0.5
        })
        
    except Exception as e:
        return jsonify({
            'success': False,
            'error': str(e)
        }), 500

if __name__ == '__main__':
    print("Starting AR House Measurement Photo Processing Server...")
    print("Server will be available at: http://localhost:5000")
    print("Health check: http://localhost:5000/health")
    print("API info: http://localhost:5000/api/info")
    
    # Run the server
    app.run(
        host='0.0.0.0',
        port=5000,
        debug=True,
        threaded=True
    )
