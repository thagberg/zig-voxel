struct Transform {
    float2 scale;     // display coordinates → clip space
    float2 translate;
};
[[vk::push_constant]] Transform transform;

[[vk::binding(0, 0)]] Texture2D<float4> tex;
[[vk::binding(1, 0)]] SamplerState texSampler;

struct VSIn {
  [[vk::location(0)]] float2 position;
  [[vk::location(1)]] float2 uv;
  [[vk::location(2)]] float4 color;
};

struct VSOut {
  float4 position : SV_Position;
  float2 uv : TEXCOORD0;
  float4 color : COLOR0;
};

[shader("vertex")]
VSOut vsMain(VSIn input) {
  VSOut o;
  o.position = float4(input.position * transform.scale + transform.translate, 0.0, 1.0);
  o.uv = input.uv;
  o.color = input.color;
  return o;
}

[shader("fragment")]
float4 fsMain(VSOut input) : SV_Target {
  return input.color * tex.Sample(texSampler, input.uv);
  // return float4(1.0, 0.0, 0.0, 1.0);
}
