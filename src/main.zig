const std = @import("std");
const builtin = @import("builtin");
const fg = @import("framegraph");
const shaders = @import("shaders");

const Vertex = extern struct {
    position: [2]f32,
    color: [4]u8,
};

const DrawData = struct {
    pipeline: *const fg.Pipeline,
    vbuf: *const fg.Buffer
};

fn drawTriangle(draw_data: DrawData, pc: *fg.PassContext) !void {
    pc.cmd.bindPipeline(draw_data.pipeline);
    pc.cmd.bindVertexBuffers(0, &.{.{ .buffer = draw_data.vbuf}});
    pc.cmd.draw(3, 1, 0, 0);
}

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;

    var instance = try fg.Instance.init(gpa, .{
        .app_name = "voxel",
        .validation = .{ .enabled = builtin.mode == .debug },
        .extensions = fg.Window.requiredInstanceExtensions(),
    });
    defer instance.deinit();

    var window = try fg.Window.init(&instance, .{ .title = "voxel", .width = 1280, .height = 720 });
    defer window.deinit();
    window.bindUserPointer();
    var surface = try window.createSurface(&instance);
    defer surface.deinit();

    var device = try fg.Device.init(gpa, &instance, .{ .compatible_surface = &surface });
    defer device.deinit();

    const size = window.framebufferSize();
    var swapchain = try fg.Swapchain.init(&device, &surface, .{ .width = size.width, .height = size.height });
    defer swapchain.deinit();

    const vertices = [_]Vertex{
        .{ .position = .{ 0.0, -0.8 }, .color = .{ 255, 0, 0, 255 } },
        .{ .position = .{ 0.7, 0.6 }, .color = .{ 0, 255, 0, 255 } },
        .{ .position = .{ -0.7, 0.6 }, .color = .{ 0, 0, 255, 255 } },
    };
    var vertex_buffer = try fg.Buffer.init(&device, .{
        .size = @sizeOf(@TypeOf(vertices)),
        .usage = .{ .vertex = true },
        .memory = .upload,
        .name = "triangle vertices",
    });
    defer vertex_buffer.deinit(&device);
    try vertex_buffer.write(&device, 0, std.mem.asBytes(&vertices));

    // The shader has no bindings, so the pipeline layout is empty.
    var layout = try fg.PipelineLayout.init(&device, gpa, .{});
    defer layout.deinit(&device);
    var module = try fg.Shader.init(&device, &shaders.triangle.spirv);
    defer module.deinit(&device);
    var pipeline = try fg.Pipeline.initGraphics(&device, .{
        .layout = &layout,
        .vertex = .{ .shader = &module, .entry_point = "vsMain" },
        .vertex_layout = .{
            .buffers = &.{.{ .binding = 0, .stride = @sizeOf(Vertex) }},
            .attributes = &.{
                .{ .location = 0, .format = .r32g32_sfloat, .offset = @offsetOf(Vertex, "position") },
                .{ .location = 1, .format = .r8g8b8a8_unorm, .offset = @offsetOf(Vertex, "color") },
            },
        },
        .fragment = .{ .shader = &module, .entry_point = "fsMain" },
        .color_targets = &.{.{ .format = swapchain.format }},
        .name = "triangle",
    });
    defer pipeline.deinit(&device);

    var frames = try fg.FrameResources.init(gpa, &device, .{});
    defer frames.deinit();
    var graph = try fg.FrameGraph.init(gpa, &device, .{});
    defer graph.deinit();

    while (!window.shouldClose()) {
        fg.Window.pollEvents();
        if (window.isKeyDown(.escape)) window.setShouldClose(true);
        if (window.isMinimized()) {
            fg.Window.waitEvents();
            continue;
        }
        if (window.takeResized() or swapchain.needs_recreate) {
            const s = window.framebufferSize();
            try swapchain.resize(s.width, s.height);
        }

        try graph.beginFrame(gpa, try frames.begin());
        const backbuffer = try graph.acquireBackbuffer(&swapchain) orelse {
            // Swapchain out of date: drop this frame, resize next iteration.
            try graph.cancelFrame();
            continue;
        };

        var pass = try graph.addRenderPass("triangle");
        try pass.colorAttachment(backbuffer, .{ .load = .clear, .clear = .{ .float = .{ 0.05, 0.05, 0.08, 1 } } });
        try pass.useBuffer(try graph.importBuffer("vertices", &vertex_buffer), .vertex);
        try pass.execute(DrawData{
            .pipeline = &pipeline,
            .vbuf = &vertex_buffer
        }, drawTriangle);

        try graph.addPresentPass(backbuffer);
        const result = try graph.execute();
        if (result.present) |p| if (p != .ok) {
            const s = window.framebufferSize();
            try swapchain.resize(s.width, s.height);
        };
    }
    try graph.waitIdle();
}
