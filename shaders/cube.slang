struct Uniform {
  float4x4 model;
  float4x4 view;
  float4x4 projection;
  float4 color;
};

[[vk::binding(0, 0)]] ConstantBuffer<Uniform> constants;

struct VSIn {
  [[vk::location(0)]] float3 position;
  // [[vk::location(1)]] float4 color;
};

struct VSOut {
    float4 position : SV_Position;
    float3 color : COLOR0;
};

[shader("vertex")]
VSOut vsMain(VSIn input) {
    VSOut o;
    o.position = mul(mul(mul(float4(input.position, 1.0), constants.model), constants.view), constants.projection);
    o.color = constants.color.xyz;
    return o;
}

[shader("fragment")]
float4 fsMain(VSOut input) : SV_Target0 {
    return float4(input.color, 1.0);
}
