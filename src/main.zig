const std = @import("std");
const builtin = @import("builtin");
const fg = @import("framegraph");
const shaders = @import("shaders");

fn drawTriangle(pipeline: *const fg.Pipeline, pc: *fg.PassContext) !void {
    pc.cmd.bindPipeline(pipeline);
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

    // The shader has no bindings, so the pipeline layout is empty.
    var layout = try fg.PipelineLayout.init(&device, gpa, .{});
    defer layout.deinit(&device);
    var module = try fg.Shader.init(&device, &shaders.triangle.spirv);
    defer module.deinit(&device);
    var pipeline = try fg.Pipeline.initGraphics(&device, .{
        .layout = &layout,
        .vertex = .{ .shader = &module, .entry_point = "vsMain" },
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
        try pass.execute(@as(*const fg.Pipeline, &pipeline), drawTriangle);

        try graph.addPresentPass(backbuffer);
        const result = try graph.execute();
        if (result.present) |p| if (p != .ok) {
            const s = window.framebufferSize();
            try swapchain.resize(s.width, s.height);
        };
    }
    try graph.waitIdle();
}
