// A hard-coded, vertex-colored triangle: no vertex buffer, no bindings.

struct VSOut {
    float4 position : SV_Position;
    float3 color : COLOR0;
};

static const float2 positions[3] = { float2(0.0, -0.6), float2(0.6, 0.6), float2(-0.6, 0.6) };
static const float3 colors[3] = { float3(1, 0.0, 0.0), float3(0.0, 1, 0.0), float3(0.0, 0.0, 1) };

[shader("vertex")]
VSOut vsMain(uint vid : SV_VertexID) {
    VSOut o;
    o.position = float4(positions[vid], 0.0, 1.0);
    o.color = colors[vid];
    return o;
}

[shader("fragment")]
float4 fsMain(VSOut input) : SV_Target0 {
    return float4(input.color, 1.0);
}
