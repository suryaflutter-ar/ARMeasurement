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
                                constant float &motionMagnitude [[buffer(7)]])  // NEW: Motion parameter
{
    float4 world = float4(in.world, 1.0);
    float4 cam = viewMatrix * world;
    
    if (cam.z <= 0.0) {
        discard_fragment();
    }

    float x = (intr[0][0] * (cam.x / cam.z)) + intr[0][2];
    float y = (intr[1][1] * (cam.y / cam.z)) + intr[1][2];
    float3 uvPoint = float3(x / frameResolution.x, y / frameResolution.y, 1.0);
    float2 uv = (displayMatrix * uvPoint).xy;

    // ✅ ULTRA-AGGRESSIVE FIX 1: Motion-adaptive UV margins
    // During motion, expand margins dramatically to prevent edge artifacts
    float motionFactor = clamp(motionMagnitude * 10.0, 0.0, 1.0);
    float dynamicMargin = 0.015 + (0.025 * motionFactor);  // Up to 4% margin during fast motion
    
    if (uv.x < dynamicMargin || uv.x > (1.0 - dynamicMargin) ||
        uv.y < dynamicMargin || uv.y > (1.0 - dynamicMargin)) {
        discard_fragment();
    }

    // ✅ ULTRA-AGGRESSIVE FIX 2: Motion-scaled depth tolerance
    // The faster we move, the STRICTER we get with depth matching
    if (depthAvailable == 1u) {
        float sceneDepth = depthTex.sample(cameraSampler, uv).r;
        float depthDistance = cam.z;
        
        // Make tolerance MUCH stricter during motion
        // At rest: use half tolerance
        // During fast motion: use only 20% of tolerance
        float motionScale = mix(0.5, 0.2, motionFactor);
        float strictTolerance = depthTolerance * motionScale;
        
        if (sceneDepth <= 0.001) {
            discard_fragment();
        }
        
        float depthDiff = abs(depthDistance - sceneDepth);
        if (depthDiff > strictTolerance) {
            discard_fragment();
        }
        
        // ✅ ULTRA-AGGRESSIVE FIX 3: Stricter surface continuity during motion
        float2 texelSize = 1.0 / frameResolution;
        
        // During motion, check MORE neighbors for better edge detection
        int neighborCount = motionFactor > 0.3 ? 8 : 4;
        float2 offsets[8] = {
            float2(texelSize.x, 0),
            float2(-texelSize.x, 0),
            float2(0, texelSize.y),
            float2(0, -texelSize.y),
            float2(texelSize.x, texelSize.y),
            float2(-texelSize.x, texelSize.y),
            float2(texelSize.x, -texelSize.y),
            float2(-texelSize.x, -texelSize.y)
        };
        
        float depthVarianceSum = 0.0;
        int validNeighbors = 0;
        float maxDepthDiff = 0.0;
        
        for (int i = 0; i < neighborCount; i++) {
            float2 sampleUV = uv + offsets[i];
            if (sampleUV.x >= dynamicMargin && sampleUV.x <= (1.0 - dynamicMargin) &&
                sampleUV.y >= dynamicMargin && sampleUV.y <= (1.0 - dynamicMargin)) {
                float neighborDepth = depthTex.sample(cameraSampler, sampleUV).r;
                if (neighborDepth > 0.001) {
                    float diff = abs(sceneDepth - neighborDepth);
                    depthVarianceSum += diff;
                    maxDepthDiff = max(maxDepthDiff, diff);
                    validNeighbors++;
                }
            }
        }
        
        // ✅ MUCH stricter variance thresholds during motion
        if (validNeighbors >= 4) {
            float avgVariance = depthVarianceSum / float(validNeighbors);
            
            // During motion, use even tighter thresholds
            float varianceThreshold = strictTolerance * mix(0.3, 0.15, motionFactor);
            float maxDiffThreshold = strictTolerance * mix(0.8, 0.4, motionFactor);
            
            if (avgVariance > varianceThreshold || maxDepthDiff > maxDiffThreshold) {
                discard_fragment();
            }
        } else {
            discard_fragment();
        }
        
        // ✅ ULTRA-AGGRESSIVE FIX 4: Enhanced gradient detection during motion
        float depthGradientX = abs(
            depthTex.sample(cameraSampler, uv + float2(texelSize.x, 0)).r -
            depthTex.sample(cameraSampler, uv - float2(texelSize.x, 0)).r
        );
        float depthGradientY = abs(
            depthTex.sample(cameraSampler, uv + float2(0, texelSize.y)).r -
            depthTex.sample(cameraSampler, uv - float2(0, texelSize.y)).r
        );
        
        float gradientMagnitude = sqrt(depthGradientX * depthGradientX + depthGradientY * depthGradientY);
        
        // During motion, be MUCH more aggressive with edge rejection
        float gradientThreshold = strictTolerance * mix(0.4, 0.2, motionFactor);
        if (gradientMagnitude > gradientThreshold) {
            discard_fragment();
        }
        
        // ✅ ULTRA-AGGRESSIVE FIX 5: Secondary depth validation
        // Check if depth is consistent across a wider area during motion
        if (motionFactor > 0.3) {
            float2 widerOffsets[4] = {
                float2(texelSize.x * 2.0, 0),
                float2(-texelSize.x * 2.0, 0),
                float2(0, texelSize.y * 2.0),
                float2(0, -texelSize.y * 2.0)
            };
            
            int widerValidCount = 0;
            float widerVariance = 0.0;
            
            for (int i = 0; i < 4; i++) {
                float2 sampleUV = uv + widerOffsets[i];
                if (sampleUV.x >= dynamicMargin && sampleUV.x <= (1.0 - dynamicMargin) &&
                    sampleUV.y >= dynamicMargin && sampleUV.y <= (1.0 - dynamicMargin)) {
                    float widerDepth = depthTex.sample(cameraSampler, sampleUV).r;
                    if (widerDepth > 0.001) {
                        widerVariance += abs(sceneDepth - widerDepth);
                        widerValidCount++;
                    }
                }
            }
            
            // If wider area shows depth variation, reject
            if (widerValidCount >= 2) {
                float avgWiderVariance = widerVariance / float(widerValidCount);
                if (avgWiderVariance > strictTolerance * 0.5) {
                    discard_fragment();
                }
            }
        }
    }

    // ✅ FIX 6: Motion-aware color sampling
    float4 color = cameraTex.sample(cameraSampler, uv);
    
    // During motion, skip bilateral filtering to avoid smearing
    if (motionFactor < 0.3) {
        float2 texelSize = 1.0 / frameResolution;
        float2 offsets[4] = {
            float2(texelSize.x, 0),
            float2(-texelSize.x, 0),
            float2(0, texelSize.y),
            float2(0, -texelSize.y)
        };
        
        float4 neighborSum = float4(0);
        float weightSum = 0.0;
        float centerLum = dot(color.rgb, float3(0.299, 0.587, 0.114));
        
        for (int i = 0; i < 4; i++) {
            float2 sampleUV = uv + offsets[i];
            if (sampleUV.x >= dynamicMargin && sampleUV.x <= (1.0 - dynamicMargin) &&
                sampleUV.y >= dynamicMargin && sampleUV.y <= (1.0 - dynamicMargin)) {
                float4 neighborColor = cameraTex.sample(cameraSampler, sampleUV);
                float neighborLum = dot(neighborColor.rgb, float3(0.299, 0.587, 0.114));
                
                float lumDiff = abs(centerLum - neighborLum);
                float weight = exp(-lumDiff * 15.0);  // Even tighter
                
                neighborSum += neighborColor * weight;
                weightSum += weight;
            }
        }
        
        // Minimal blending
        if (weightSum > 0.0) {
            float4 avgColor = neighborSum / weightSum;
            color.rgb = mix(color.rgb, avgColor.rgb, 0.03);  // Only 3%
        }
    }

    float luminance = dot(color.rgb, float3(0.299, 0.587, 0.114));
    float saturation = 1.08;
    color.rgb = mix(float3(luminance), color.rgb, saturation);
    color.rgb = pow(color.rgb, float3(0.98));

    // ✅ FIX 7: Motion-aware temporal blending
    float frameCount = float(frameIndex) + 1.0;
    
    // During motion, use MUCH lower blend factors for faster updates
    float baseBlend = 1.0 / (1.0 + frameCount * mix(0.5, 0.2, motionFactor));
    
    float distanceWeight = 1.0 / (1.0 + cam.z * 0.4);
    baseBlend *= mix(0.5, 1.0, distanceWeight);
    
    // During motion, allow higher blend factors for faster adaptation
    float minBlend = mix(0.02, 0.10, motionFactor);
    float maxBlend = mix(0.25, 0.40, motionFactor);
    float blendFactor = clamp(baseBlend, minBlend, maxBlend);

    return float4(color.rgb, blendFactor);
}
