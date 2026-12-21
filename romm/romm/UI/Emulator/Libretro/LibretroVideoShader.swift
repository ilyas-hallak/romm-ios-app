/// The shaders behind `LibretroMetalRenderer`, compiled at runtime. Kept as
/// source rather than a .metal file so the build does not depend on the Metal
/// toolchain, which Xcode no longer ships by default. It is small enough that
/// compiling it once per game start costs nothing noticeable.
enum LibretroVideoShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    // Matches LibretroABI.PixelFormat.
    constant uint pixelFormatRGB1555 = 0;
    constant uint pixelFormatXRGB8888 = 1;
    constant uint pixelFormatRGB565 = 2;
    constant uint pixelFormatRGBA8888 = 100;

    // Matches LibretroMetalRenderer.FrameLayout.
    struct FrameLayout {
        uint pitch;
        uint pixelFormat;
    };

    // One triangle that covers the whole target, no vertex buffer needed.
    vertex float4 libretroVertex(uint vertexID [[vertex_id]]) {
        float2 corner = float2((vertexID << 1) & 2, vertexID & 2);
        return float4(corner * 2.0 - 1.0, 0.0, 1.0);
    }

    // The target is exactly as large as the frame, so every fragment is one source
    // pixel and the frame buffer is read as the core wrote it, without first
    // converting it into a texture format. In the classic picture the scaling to
    // the screen is left to Core Animation and its nearest filter, the sharp
    // picture draws this into a texture first and scales it below.
    fragment float4 libretroFragment(
        float4 position [[position]],
        device const uchar *frame [[buffer(0)]],
        constant FrameLayout &layout [[buffer(1)]]
    ) {
        uint2 pixel = uint2(position.xy);
        device const uchar *row = frame + pixel.y * layout.pitch;

        switch (layout.pixelFormat) {
        case pixelFormatRGB565: {
            uint value = ((device const ushort *)row)[pixel.x];
            return float4(float((value >> 11) & 31) / 31.0,
                          float((value >> 5) & 63) / 63.0,
                          float(value & 31) / 31.0,
                          1.0);
        }
        case pixelFormatRGB1555: {
            uint value = ((device const ushort *)row)[pixel.x];
            return float4(float((value >> 10) & 31) / 31.0,
                          float((value >> 5) & 31) / 31.0,
                          float(value & 31) / 31.0,
                          1.0);
        }
        case pixelFormatXRGB8888: {
            uint value = ((device const uint *)row)[pixel.x];
            return float4(float((value >> 16) & 255) / 255.0,
                          float((value >> 8) & 255) / 255.0,
                          float(value & 255) / 255.0,
                          1.0);
        }
        case pixelFormatRGBA8888: {
            uchar4 value = ((device const uchar4 *)row)[pixel.x];
            return float4(float3(value.rgb) / 255.0, 1.0);
        }
        default:
            return float4(0.0, 0.0, 0.0, 1.0);
        }
    }

    // Zero-copy HW-render path: the shared IOSurface-backed texture already
    // holds exactly the pixels to show (BGRA8, matching the drawable), so this
    // samples it directly instead of unpacking a byte layout.
    struct LibretroHWVertexOut {
        float4 position [[position]];
    };

    vertex LibretroHWVertexOut libretroHWVertex(uint vertexID [[vertex_id]]) {
        float2 corner = float2((vertexID << 1) & 2, vertexID & 2);
        LibretroHWVertexOut out;
        out.position = float4(corner * 2.0 - 1.0, 0.0, 1.0);
        return out;
    }

    // `position.xy` are target-pixel coordinates, (0,0) at the top left, same
    // convention `libretroFragment` above relies on for `frame`. Row 0 of
    // `source` is the top of the picture exactly when the core already
    // compensates for GL's bottom-up framebuffer storage (bottom_left_origin
    // == false); the other case needs the row read from the bottom instead,
    // `flipped` carries that bit over instead of paying for a CPU-side row
    // flip (see hwRenderReadbackCurrentFBO's gBottomLeftOrigin handling).
    fragment float4 libretroHWFragment(
        LibretroHWVertexOut in [[stage_in]],
        texture2d<float, access::read> source [[texture(0)]],
        constant uint &flipped [[buffer(0)]]
    ) {
        uint2 pixel = uint2(in.position.xy);
        uint y = flipped != 0 ? (source.get_height() - 1 - pixel.y) : pixel.y;
        return source.read(uint2(pixel.x, y));
    }

    // Matches LibretroMetalRenderer.SharpLayout.
    struct SharpLayout {
        float2 sourceSize;
        float2 targetSize;
        float2 prescale;
    };

    // Sharp bilinear: the same picture as prescaling `source` by the whole
    // number `prescale` with nearest and then stretching that bilinearly to the
    // target, in one linear tap. Inside a source pixel the coordinate snaps to
    // its centre, only the outer 1 / prescale of it blends into the neighbour.
    fragment float4 libretroSharpFragment(
        LibretroHWVertexOut in [[stage_in]],
        texture2d<float> source [[texture(0)]],
        constant SharpLayout &layout [[buffer(0)]]
    ) {
        constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
        float2 texel = in.position.xy / layout.targetSize * layout.sourceSize;
        float2 texelFloor = floor(texel);
        float2 centerDistance = texel - texelFloor - 0.5;
        float2 region = 0.5 - 0.5 / layout.prescale;
        float2 blend = (centerDistance - clamp(centerDistance, -region, region)) * layout.prescale + 0.5;
        return source.sample(linearSampler, (texelFloor + blend) / layout.sourceSize);
    }
    """
}
