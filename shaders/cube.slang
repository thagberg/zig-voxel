struct MVP {
  // float4x4 model;
  float4x4 view;
  float4x4 projection;
};

[[vk::binding(0, 0)]] ConstantBuffer<MVP> mvp;

struct VSIn {
  [[vk::location(0)]] float3 position;
  [[vk::location(1)]] float4 color;
};

struct VSOut {
    float4 position : SV_Position;
    float3 color : COLOR0;
};

// static const float2 positions[3] = { float2(0.0, -0.6), float2(0.6, 0.6), float2(-0.6, 0.6) };
// static const float3 colors[3] = { float3(1, 0.0, 0.0), float3(0.0, 1, 0.0), float3(0.0, 0.0, 1) };

[shader("vertex")]
VSOut vsMain(VSIn input) {
    VSOut o;
    o.position = mul(mul(float4(input.position, 1.0), mvp.view), mvp.projection);
    o.color = input.color.xyz;
    return o;
}

[shader("fragment")]
float4 fsMain(VSOut input) : SV_Target0 {
    return float4(input.color, 1.0);
}
