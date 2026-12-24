struct MVP {
  float4x4 model;
  float4x4 view;
  float4x4 projection;
};

[[vk::binding(0, 0)]] ConstantBuffer<MVP> mvp;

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
    o.position = mul(mul(mul(float4(input.position, 1.0), mvp.model), mvp.view), mvp.projection);
    // o.color = input.color.xyz;
    o.color = float3(1.0, 0.0, 0.0);
    return o;
}

[shader("fragment")]
float4 fsMain(VSOut input) : SV_Target0 {
    return float4(input.color, 1.0);
}
