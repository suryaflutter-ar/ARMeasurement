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
                                constant float3x3 &displayMatrix [[buffer(6)]],
                                constant float4 &motionInfo [[buffer(7)]])
{
    // ============================================================================
    // STEP 1: World to Camera Projection
    // ============================================================================
    float4 world = float4(in.world, 1.0);
    float4 cam = viewMatrix * world;
    
    // Reject points behind camera (stricter threshold)
    if (cam.z <= 0.02) {  // ✅ FIX: Increased from 0.01 for more stability
        discard_fragment();
    }

    // ============================================================================
    // STEP 2: Camera to UV Projection
    // ============================================================================
    float x = (intr[0][0] * (cam.x / cam.z)) + intr[0][2];
    float y = (intr[1][1] * (cam.y / cam.z)) + intr[1][2];
    float3 uvPoint = float3(x / frameResolution.x, y / frameResolution.y, 1.0);
    float2 uv = (displayMatrix * uvPoint).xy;

    // ✅ FIX: Stricter UV bounds to prevent edge artifacts
    const float UV_MARGIN = 0.02;  // Increased from 0.01
    if (uv.x < UV_MARGIN || uv.x > (1.0 - UV_MARGIN) ||
        uv.y < UV_MARGIN || uv.y > (1.0 - UV_MARGIN)) {
        discard_fragment();
    }

    // ============================================================================
    // STEP 3: MOTION-AWARE DEPTH VALIDATION
    // ============================================================================
    float isMoving = motionInfo.x;
    float angularVelocity = motionInfo.y;
    float stabilityRatio = motionInfo.z;
    
    if (depthAvailable == 1u) {
        float sceneDepth = depthTex.sample(cameraSampler, uv).r;
        float meshDepth = cam.z;
        
        // ✅ FIX: Adaptive tolerance based on motion state
        float effectiveTolerance = depthTolerance;
        if (isMoving > 0.5) {
            // During motion, use much stricter tolerance
            effectiveTolerance *= 0.5;
        } else if (stabilityRatio < 1.0) {
            // Recently stopped moving - still be careful
            effectiveTolerance *= (0.6 + 0.4 * stabilityRatio);
        }
        
        // Reject invalid depths
        if (sceneDepth <= 0.001 || sceneDepth > 50.0) {
            discard_fragment();
        }
        
        // ✅ FIX: More aggressive depth difference rejection
        float depthDiff = abs(meshDepth - sceneDepth);
        float relativeDepthDiff = depthDiff / sceneDepth;  // Relative difference
        
        // Reject based on absolute OR relative difference
        if (depthDiff > effectiveTolerance || relativeDepthDiff > 0.1) {
            discard_fragment();
        }
        
        // ============================================================================
        // STEP 4: ENHANCED SURFACE CONTINUITY VALIDATION
        // ============================================================================
        float2 texelSize = 1.0 / frameResolution;
        
        // ✅ FIX: Check more neighbors for better edge detection
        float2 neighborOffsets[8] = {
            float2(texelSize.x, 0),
            float2(-texelSize.x, 0),
            float2(0, texelSize.y),
            float2(0, -texelSize.y),
            float2(texelSize.x, texelSize.y),
            float2(-texelSize.x, texelSize.y),
            float2(texelSize.x, -texelSize.y),
            float2(-texelSize.x, -texelSize.y)
        };
        
        int validNeighbors = 0;
        float maxNeighborDiff = 0.0;
        float avgNeighborDiff = 0.0;
        float minNeighborDepth = 1000.0;
        float maxNeighborDepth = 0.0;
        
        for (int i = 0; i < 8; i++) {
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
                minNeighborDepth = min(minNeighborDepth, neighborDepth);
                maxNeighborDepth = max(maxNeighborDepth, neighborDepth);
                validNeighbors++;
            }
        }
        
        // ✅ FIX: Stricter continuity checks
        if (validNeighbors >= 3) {
            avgNeighborDiff /= float(validNeighbors);
            
            // Check for depth discontinuity (object boundaries)
            float depthRange = maxNeighborDepth - minNeighborDepth;
            float continuityThreshold = effectiveTolerance * 0.4;  // Stricter than before
            
            // Reject if we're at an edge or discontinuity
            if (avgNeighborDiff > continuityThreshold ||
                maxNeighborDiff > effectiveTolerance * 0.8 ||
                depthRange > effectiveTolerance * 1.5) {
                discard_fragment();
            }
            
            // ✅ FIX: Additional check for outliers
            // If this pixel's depth is significantly different from all neighbors
            float depthFromAvg = abs(sceneDepth - (minNeighborDepth + maxNeighborDepth) * 0.5);
            if (depthFromAvg > effectiveTolerance * 0.7) {
                discard_fragment();
            }
        }
        
        // ============================================================================
        // STEP 5: MOTION-AWARE GRADIENT CHECK
        // ============================================================================
        float depthDx = abs(
            depthTex.sample(cameraSampler, uv + float2(texelSize.x, 0)).r -
            depthTex.sample(cameraSampler, uv - float2(texelSize.x, 0)).r
        );
        float depthDy = abs(
            depthTex.sample(cameraSampler, uv + float2(0, texelSize.y)).r -
            depthTex.sample(cameraSampler, uv - float2(0, texelSize.y)).r
        );
        
        float gradient = sqrt(depthDx * depthDx + depthDy * depthDy);
        
        // ✅ FIX: Stricter gradient threshold during motion
        float gradientThreshold = effectiveTolerance * 0.5;
        if (isMoving > 0.5) {
            gradientThreshold *= 0.6;  // Even stricter during motion
        }
        
        if (gradient > gradientThreshold) {
            discard_fragment();
        }
        
        // ============================================================================
        // STEP 6: ANGULAR MOTION CHECK
        // ============================================================================
        // ✅ FIX: Reject pixels at edges when rotating
        if (angularVelocity > 0.01) {
            // During rotation, be extra careful at screen edges
            float edgeDistance = min(
                min(uv.x, 1.0 - uv.x),
                min(uv.y, 1.0 - uv.y)
            );
            
            if (edgeDistance < 0.1) {
                // Near edges during rotation - check depth more strictly
                if (depthDiff > effectiveTolerance * 0.3) {
                    discard_fragment();
                }
            }
        }
    }

    // ============================================================================
    // STEP 7: COLOR SAMPLING
    // ============================================================================
    float4 color = cameraTex.sample(cameraSampler, uv);
    
    // ✅ FIX: Skip filtering during motion to prevent blur
    if (isMoving < 0.5 && stabilityRatio > 0.8) {
        // Only apply filtering when stable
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
                float weight = exp(-lumDiff * 12.0);  // Stricter similarity
                
                filteredSum += neighborColor * weight;
                weightSum += weight;
            }
        }
        
        // Very subtle blending - reduced to 5%
        if (weightSum > 0.0) {
            float4 filtered = filteredSum / weightSum;
            color.rgb = mix(color.rgb, filtered.rgb, 0.05);
        }
    }

    // ============================================================================
    // STEP 8: COLOR ENHANCEMENT
    // ============================================================================
    float luminance = dot(color.rgb, float3(0.299, 0.587, 0.114));
    
    // Minimal adjustments
    float saturation = 1.08;  // Reduced from 1.12
    color.rgb = mix(float3(luminance), color.rgb, saturation);
    
    // Very subtle gamma
    color.rgb = pow(color.rgb, float3(0.98));

    // ============================================================================
    // STEP 9: ADAPTIVE TEMPORAL BLENDING
    // ============================================================================
    float frameCount = float(frameIndex) + 1.0;
    
    // ✅ FIX: Motion-aware blending
    float baseBlendFactor = 1.0 / (1.0 + frameCount * 0.5);
    
    // During motion, use less blending (update faster)
    if (isMoving > 0.5) {
        baseBlendFactor = min(0.6, baseBlendFactor * 3.0);  // Much faster updates
    } else if (stabilityRatio < 1.0) {
        // Recently stabilized - still update fairly quickly
        baseBlendFactor = min(0.4, baseBlendFactor * (1.0 + (1.0 - stabilityRatio) * 2.0));
    }
    
    // Distance-based adjustment
    float distanceFactor = 1.0 / (1.0 + cam.z * 0.2);
    float blendFactor = baseBlendFactor * mix(0.7, 1.0, distanceFactor);
    
    // ✅ FIX: Wider range for motion adaptation
    blendFactor = clamp(blendFactor, 0.02, isMoving > 0.5 ? 0.5 : 0.25);

    return float4(color.rgb, blendFactor);
}
