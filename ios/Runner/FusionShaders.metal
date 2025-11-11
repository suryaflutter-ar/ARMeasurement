#include <metal_stdlib>
using namespace metal;

struct FusionVertexIn {
    float3 world;
    float2 atlasUV;
};

struct FusionVertexOut {
    float4 position [[position]];
    float3 world;
    float2 atlasUV;
};

vertex FusionVertexOut fusion_vertex(const device FusionVertexIn *vertices [[buffer(0)]],
                                     uint vid [[vertex_id]]) {
    FusionVertexOut out;
    FusionVertexIn v = vertices[vid];
    float2 clip = float2(v.atlasUV.x * 2.0 - 1.0, v.atlasUV.y * 2.0 - 1.0);
    out.position = float4(clip, 0.0, 1.0);
    out.world = v.world;
    out.atlasUV = v.atlasUV;
    return out;
}

fragment float4 fusion_fragment(FusionVertexOut in [[stage_in]],
                                texture2d<float, access::sample> cameraTex [[texture(0)]],
                                texture2d<float, access::sample> depthTex [[texture(1)]],
                                sampler cameraSampler [[sampler(0)]],
                                constant float3x3 &intr [[buffer(0)]],
                                constant float4x4 &viewMatrix [[buffer(1)]],
                                constant float2 &frameResolution [[buffer(2)]],
                                constant uint &frameIndex [[buffer(3)]],
                                constant uint &depthAvailable [[buffer(4)]],
                                constant float &depthTolerance [[buffer(5)]],
                                constant float3x3 &displayMatrix [[buffer(6)]])
{
    // ============================================================================
    // STEP 1: World to Camera Projection
    // ============================================================================
    float4 world = float4(in.world, 1.0);
    float4 cam = viewMatrix * world;
    
    // Reject points behind camera
    if (cam.z <= 0.01) {  // Increased from 0.0 for stability
        discard_fragment();
    }

    // ============================================================================
    // STEP 2: Camera to UV Projection
    // ============================================================================
    float x = (intr[0][0] * (cam.x / cam.z)) + intr[0][2];
    float y = (intr[1][1] * (cam.y / cam.z)) + intr[1][2];
    float3 uvPoint = float3(x / frameResolution.x, y / frameResolution.y, 1.0);
    float2 uv = (displayMatrix * uvPoint).xy;

    // Reasonable UV bounds - not too aggressive
    const float UV_MARGIN = 0.01;  // 1% margin - balanced
    if (uv.x < UV_MARGIN || uv.x > (1.0 - UV_MARGIN) ||
        uv.y < UV_MARGIN || uv.y > (1.0 - UV_MARGIN)) {
        discard_fragment();
    }

    // ============================================================================
    // STEP 3: CRITICAL - Depth Validation (Main Fix for Dragging)
    // ============================================================================
    if (depthAvailable == 1u) {
        float sceneDepth = depthTex.sample(cameraSampler, uv).r;
        float meshDepth = cam.z;
        
        // ✅ KEY FIX: Use reasonable depth tolerance
        float effectiveTolerance = depthTolerance;
        
        // Reject invalid depths
        if (sceneDepth <= 0.001 || sceneDepth > 50.0) {
            discard_fragment();
        }
        
        // ✅ PRIMARY DEPTH CHECK: Is this fragment at the right depth?
        float depthDiff = abs(meshDepth - sceneDepth);
        if (depthDiff > effectiveTolerance) {
            discard_fragment();
        }
        
        // ============================================================================
        // STEP 4: Surface Continuity Validation
        // ============================================================================
        // This is THE KEY to preventing texture jumping between objects
        float2 texelSize = 1.0 / frameResolution;
        
        // Check 4 immediate neighbors (cross pattern)
        float2 neighborOffsets[4] = {
            float2(texelSize.x, 0),
            float2(-texelSize.x, 0),
            float2(0, texelSize.y),
            float2(0, -texelSize.y)
        };
        
        int validNeighbors = 0;
        float maxNeighborDiff = 0.0;
        float avgNeighborDiff = 0.0;
        
        for (int i = 0; i < 4; i++) {
            float2 neighborUV = uv + neighborOffsets[i];
            
            // Check bounds
            if (neighborUV.x < UV_MARGIN || neighborUV.x > (1.0 - UV_MARGIN) ||
                neighborUV.y < UV_MARGIN || neighborUV.y > (1.0 - UV_MARGIN)) {
                continue;
            }
            
            float neighborDepth = depthTex.sample(cameraSampler, neighborUV).r;
            if (neighborDepth > 0.001 && neighborDepth < 50.0) {
                float diff = abs(sceneDepth - neighborDepth);
                maxNeighborDiff = max(maxNeighborDiff, diff);
                avgNeighborDiff += diff;
                validNeighbors++;
            }
        }
        
        // ✅ CRITICAL CHECK: Surface must be continuous
        if (validNeighbors >= 2) {
            avgNeighborDiff /= float(validNeighbors);
            
            // If depth varies significantly in local area, we're at an edge
            // Reject to prevent texture bleeding across edges
            float continuityThreshold = effectiveTolerance * 0.5;
            if (avgNeighborDiff > continuityThreshold || maxNeighborDiff > effectiveTolerance) {
                discard_fragment();
            }
        }
        
        // ============================================================================
        // STEP 5: Depth Gradient Check (Edge Detection)
        // ============================================================================
        // Detect sharp depth changes that indicate object boundaries
        float depthDx = abs(
            depthTex.sample(cameraSampler, uv + float2(texelSize.x, 0)).r -
            depthTex.sample(cameraSampler, uv - float2(texelSize.x, 0)).r
        );
        float depthDy = abs(
            depthTex.sample(cameraSampler, uv + float2(0, texelSize.y)).r -
            depthTex.sample(cameraSampler, uv - float2(0, texelSize.y)).r
        );
        
        float gradient = sqrt(depthDx * depthDx + depthDy * depthDy);
        
        // If gradient is too high, we're near an edge - reject
        float gradientThreshold = effectiveTolerance * 0.6;
        if (gradient > gradientThreshold) {
            discard_fragment();
        }
    }

    // ============================================================================
    // STEP 6: Color Sampling with Light Filtering
    // ============================================================================
    float4 color = cameraTex.sample(cameraSampler, uv);
    
    // Very light bilateral filter for noise reduction
    float2 texelSize = 1.0 / frameResolution;
    float2 filterOffsets[4] = {
        float2(texelSize.x, 0),
        float2(-texelSize.x, 0),
        float2(0, texelSize.y),
        float2(0, -texelSize.y)
    };
    
    float4 filteredSum = float4(0);
    float weightSum = 0.0;
    float centerLum = dot(color.rgb, float3(0.299, 0.587, 0.114));
    
    for (int i = 0; i < 4; i++) {
        float2 sampleUV = uv + filterOffsets[i];
        if (sampleUV.x >= UV_MARGIN && sampleUV.x <= (1.0 - UV_MARGIN) &&
            sampleUV.y >= UV_MARGIN && sampleUV.y <= (1.0 - UV_MARGIN)) {
            
            float4 neighborColor = cameraTex.sample(cameraSampler, sampleUV);
            float neighborLum = dot(neighborColor.rgb, float3(0.299, 0.587, 0.114));
            
            // Weight by color similarity
            float lumDiff = abs(centerLum - neighborLum);
            float weight = exp(-lumDiff * 10.0);
            
            filteredSum += neighborColor * weight;
            weightSum += weight;
        }
    }
    
    // Very subtle blending - only 8%
    if (weightSum > 0.0) {
        float4 filtered = filteredSum / weightSum;
        color.rgb = mix(color.rgb, filtered.rgb, 0.08);
    }

    // ============================================================================
    // STEP 7: Subtle Color Enhancement
    // ============================================================================
    float luminance = dot(color.rgb, float3(0.299, 0.587, 0.114));
    
    // Minimal saturation boost
    float saturation = 1.12;
    color.rgb = mix(float3(luminance), color.rgb, saturation);
    
    // Subtle gamma
    color.rgb = pow(color.rgb, float3(0.97));

    // ============================================================================
    // STEP 8: Temporal Blending
    // ============================================================================
    float frameCount = float(frameIndex) + 1.0;
    
    // Reasonable convergence speed
    float blendFactor = 1.0 / (1.0 + frameCount * 0.6);
    
    // Distance-based adjustment - closer = faster convergence
    float distanceFactor = 1.0 / (1.0 + cam.z * 0.3);
    blendFactor *= mix(0.6, 1.0, distanceFactor);
    
    // Reasonable range
    blendFactor = clamp(blendFactor, 0.03, 0.30);

    return float4(color.rgb, blendFactor);
}
