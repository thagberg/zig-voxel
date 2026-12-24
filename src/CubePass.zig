pub const CubePass = @This();

const std = @import("std");
const cube = @import("cube.zig");
const zm = @import("zmath");
const fg = @import("framegraph");
const shaders = @import("shaders");
const camera = @import("camera.zig");

const CubeVertex = extern struct {
    position: [3]f32
};

const vertices = [_]CubeVertex{
    .{ .position = .{ -0.5, -0.5, -0.5 }},   // 0
    .{ .position = .{ 0.5, -0.5, -0.5 }},    // 1
    .{ .position = .{ -0.5, 0.5, -0.5 }},    // 2
    .{ .position = .{ 0.5, 0.5, -0.5 }},     // 3
    .{ .position = .{ -0.5, -0.5, 0.5 }},    // 4
    .{ .position = .{ 0.5, -0.5, 0.5 }},     // 5
    .{ .position = .{ -0.5, 0.5, 0.5 }},     // 6
    .{ .position = .{ 0.5, 0.5, 0.5 }},      // 7
};

const indices = [_]u16{
    // back (-Z)
    0, 2, 1,
    1, 2, 3,

    // front (+Z)
    4, 5, 7,
    7, 6, 4,

    // right (+X)
    1, 3, 7,
    7, 5, 1,

    // left (-X)
    0, 4, 6,
    6, 2, 0,

    // top (+Y)
    2, 6, 7,
    7, 3, 2,

    // bottom (-Y)
    0, 1, 5,
    5, 4, 0,
};

vbuf: fg.Buffer,
ibuf: fg.Buffer,
pipeline_layout: fg.PipelineLayout,
shader_module: fg.Shader,
pipeline: fg.Pipeline,

pub fn init(device: *const fg.Device, rt_format: fg.Format, allocator: std.mem.Allocator) !CubePass {
    //
    // Pipeline (layout derived from the Slang reflection).
    var reflection = try fg.slang.Reflection.parse(allocator, shaders.cube.reflection_json);
    defer reflection.deinit();
    var derived = try fg.slang.deriveLayout(allocator, &.{&reflection}, .{});
    defer derived.deinit();
    var layout = try fg.PipelineLayout.init(device, allocator, derived.desc);
    // defer layout.deinit(&device);
    var module = try fg.Shader.init(device, &shaders.cube.spirv);
    // defer module.deinit(&device);
    const pipeline = try fg.Pipeline.initGraphics(device, .{
        .layout = &layout,
        .vertex = .{ .shader = &module, .entry_point = "vsMain" },
        .vertex_layout = .{
            .buffers = &.{.{ .binding = 0, .stride = @sizeOf(CubeVertex) }},
            .attributes = &.{
                .{ .location = 0, .format = .r32g32b32_sfloat, .offset = @offsetOf(CubeVertex, "position") }
            },
        },
        .rasterization = .{
            .cull_mode = .back,
            .front_face = .counter_clockwise
        },
        .fragment = .{ .shader = &module, .entry_point = "fsMain" },
        .color_targets = &.{.{ .format = rt_format }},
        .depth_stencil = .{ .format = .d32_sfloat },
        .name = "cube",
    });
    // defer pipeline.deinit(&device);

    var self = CubePass {
        .vbuf = try fg.Buffer.init(device, .{
            .size = @sizeOf(@TypeOf(vertices)),
            .usage = .{ .vertex = true },
            .memory = .upload,
            .name = "cube vertices",
        }),
        .ibuf = try fg.Buffer.init(device, .{
            .size = @sizeOf(@TypeOf(indices)),
            .usage = .{ .index = true },
            .memory = .upload,
            .name = "cube indices"
        }),
        .pipeline_layout = layout,
        .shader_module = module,
        .pipeline = pipeline
    };
    try self.vbuf.write(device, 0, std.mem.asBytes(&vertices));
    try self.ibuf.write(device, 0, std.mem.asBytes(&indices));

    return self;
}

const DrawData = struct {
    pipeline: *const fg.Pipeline,
    vbuf: *const fg.Buffer,
    ibuf: *const fg.Buffer,
    model: *const zm.Mat,
    cam: *const camera.Camera,
    color: *const zm.F32x4
};

const Uniform = struct {
    model: zm.Mat,
    view: zm.Mat,
    proj: zm.Mat,
    color: zm.F32x4
};

fn drawCube(draw_data: DrawData, pc: *fg.PassContext) !void {
    pc.cmd.bindPipeline(draw_data.pipeline);
    pc.cmd.bindVertexBuffers(0, &.{.{ .buffer = draw_data.vbuf}});
    pc.cmd.bindIndexBuffer(draw_data.ibuf, 0, .uint16);
    const constants = try pc.cmd.uniform(Uniform{
        .model = draw_data.model.*,
        .view = draw_data.cam.get_view(),
        .proj = draw_data.cam.get_proj(),
        .color = draw_data.color.*
    });
    pc.cmd.pushBindings(&.{.{ .binding = 0, .resource = .{ .uniform_buffer = constants } }});
    pc.cmd.drawIndexed(36, 1, 0, 0, 0);
}

pub fn deinit(self: *CubePass, device: *const fg.Device) void {
   self.vbuf.deinit(device); 
   self.ibuf.deinit(device);
   self.shader_module.deinit(device);
   self.pipeline.deinit(device);
   self.pipeline_layout.deinit(device);
}

pub fn fillRenderPass(self: *CubePass, pass: *fg.PassBuilder, rt: fg.ImageHandle, depth: fg.ImageHandle, drawcube: *const cube.Cube, cam: *const camera.Camera) !void {
    try pass.colorAttachment(rt, .{
        .load = .load,
        .store = .store
    });
    try pass.depthStencilAttachment(depth, .{
        .load = .load,
        .store = .store
    });
    try pass.execute(DrawData{
        .pipeline = &self.pipeline,
        .vbuf = &self.vbuf,
        .ibuf = &self.ibuf,
        .model = drawcube.getTransform(),
        .cam = cam,
        .color = drawcube.getColor()
    }, drawCube);
}
