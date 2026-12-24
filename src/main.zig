const std = @import("std");
const builtin = @import("builtin");
const fg = @import("framegraph");
const shaders = @import("shaders");
const zm = @import("zmath");
const sdl3 = @import("sdl3");
const camera = @import("camera.zig");

const Vertex = extern struct {
    position: [3]f32,
    color: [4]u8,
};

const DrawData = struct {
    pipeline: *const fg.Pipeline,
    vbuf: *const fg.Buffer,
    ibuf: *const fg.Buffer,
    model: *const zm.Mat,
    cam: *const camera.Camera
};

const MVP = struct {
    model: zm.Mat,
    view: zm.Mat,
    proj: zm.Mat
};

fn drawCube(draw_data: DrawData, pc: *fg.PassContext) !void {
    pc.cmd.bindPipeline(draw_data.pipeline);
    pc.cmd.bindVertexBuffers(0, &.{.{ .buffer = draw_data.vbuf}});
    pc.cmd.bindIndexBuffer(draw_data.ibuf, 0, .uint16);
    const constants = try pc.cmd.uniform(MVP{
        .model = draw_data.model.*,
        .view = draw_data.cam.get_view(),
        .proj = draw_data.cam.get_proj()
    });
    pc.cmd.pushBindings(&.{.{ .binding = 0, .resource = .{ .uniform_buffer = constants } }});
    pc.cmd.drawIndexed(36, 1, 0, 0, 0);
}

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;

    const sdl_flags = sdl3.InitFlags{
        .video = true,
        .events = true
    };
    try sdl3.init(sdl_flags);
    defer sdl3.quit(sdl_flags);

    // Xcode can crash replaying KosmicKrisp captures; VOXEL_MOLTENVK=1 selects MoltenVK instead.
    const use_moltenvk = if (init.environ_map.get("VOXEL_MOLTENVK")) |v| std.mem.eql(u8, v, "1") else false;
    var instance = try fg.Instance.init(gpa, .{
        .app_name = "voxel",
        .driver = if (use_moltenvk) .moltenvk else .auto,
        .validation = .{ .enabled = builtin.mode == .debug },
        .extensions = try sdl3.vulkan.getInstanceExtensions(),
    });
    defer instance.deinit();

    const screen_width: usize = 1280;
    const screen_height: usize = 720;
    const window = try sdl3.video.Window.init("Voxel Engine", screen_width, screen_height, .{});
    defer window.deinit();

    const sdl_surface = try sdl3.vulkan.Surface.init(
        window,
        @ptrCast(instance.handle),
        null
    );
    var surface: fg.Surface = .{
        .handle = @enumFromInt(@intFromPtr(sdl_surface.surface)),
        .instance = &instance
    };
    defer surface.deinit();

    var device = try fg.Device.init(gpa, &instance, .{ .compatible_surface = &surface });
    defer device.deinit();

    var swapchain = try fg.Swapchain.init(&device, &surface, .{ .width = screen_width, .height = screen_height });
    defer swapchain.deinit();

    const vertices = [_]Vertex{
        .{ .position = .{ -0.5, -0.5, -0.5 }, .color = .{ 255, 0, 0, 255 } },   // 0
        .{ .position = .{ 0.5, -0.5, -0.5 }, .color = .{ 0, 255, 0, 255 } },    // 1
        .{ .position = .{ -0.5, 0.5, -0.5 }, .color = .{ 0, 255, 0, 255 } },    // 2
        .{ .position = .{ 0.5, 0.5, -0.5 }, .color = .{ 0, 255, 0, 255 } },     // 3
        .{ .position = .{ -0.5, -0.5, 0.5 }, .color = .{ 255, 0, 0, 255 } },    // 4
        .{ .position = .{ 0.5, -0.5, 0.5 }, .color = .{ 0, 255, 0, 255 } },     // 5
        .{ .position = .{ -0.5, 0.5, 0.5 }, .color = .{ 0, 255, 0, 255 } },     // 6
        .{ .position = .{ 0.5, 0.5, 0.5 }, .color = .{ 0, 255, 0, 255 } },      // 7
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

    var vertex_buffer = try fg.Buffer.init(&device, .{
        .size = @sizeOf(@TypeOf(vertices)),
        .usage = .{ .vertex = true },
        .memory = .upload,
        .name = "cube vertices",
    });
    defer vertex_buffer.deinit(&device);
    try vertex_buffer.write(&device, 0, std.mem.asBytes(&vertices));
    var index_buffer = try fg.Buffer.init(&device, .{
        .size = @sizeOf(@TypeOf(indices)),
        .usage = .{ .index = true },
        .memory = .upload,
        .name = "cube indices"
    });
    defer index_buffer.deinit(&device);
    try index_buffer.write(&device, 0, std.mem.asBytes(&indices));

    var cube_transform = zm.identity();

    // Pipeline (layout derived from the Slang reflection).
    var reflection = try fg.slang.Reflection.parse(gpa, shaders.cube.reflection_json);
    defer reflection.deinit();
    var derived = try fg.slang.deriveLayout(gpa, &.{&reflection}, .{});
    defer derived.deinit();
    var layout = try fg.PipelineLayout.init(&device, gpa, derived.desc);
    defer layout.deinit(&device);
    var module = try fg.Shader.init(&device, &shaders.cube.spirv);
    defer module.deinit(&device);
    var pipeline = try fg.Pipeline.initGraphics(&device, .{
        .layout = &layout,
        .vertex = .{ .shader = &module, .entry_point = "vsMain" },
        .vertex_layout = .{
            .buffers = &.{.{ .binding = 0, .stride = @sizeOf(Vertex) }},
            .attributes = &.{
                .{ .location = 0, .format = .r32g32b32_sfloat, .offset = @offsetOf(Vertex, "position") },
                .{ .location = 1, .format = .r8g8b8a8_unorm, .offset = @offsetOf(Vertex, "color") },
            },
        },
        .rasterization = .{
            .cull_mode = .back,
            .front_face = .counter_clockwise
        },
        .fragment = .{ .shader = &module, .entry_point = "fsMain" },
        .color_targets = &.{.{ .format = swapchain.format }},
        .name = "cube",
    });
    defer pipeline.deinit(&device);

    var cam = camera.init(
        zm.f32x4(0.0, 0.0, 2.0, 1.0),
        zm.f32x4(0.0, 0.0, -1.0, 1.0),
        zm.f32x4(0.0, 1.0, 0.0, 0.0),
        std.math.degreesToRadians(90.0),
        @as(f32, @floatFromInt(screen_width)) / @as(f32, @floatFromInt(screen_height)),
        0.01,
        1000.0
    );

    var frames = try fg.FrameResources.init(gpa, &device, .{});
    defer frames.deinit();
    var graph = try fg.FrameGraph.init(gpa, &device, .{});
    defer graph.deinit();

    var last_ns = sdl3.timer.getNanosecondsSinceInit();
    var quit = false;
    while (!quit) {
        const now = sdl3.timer.getNanosecondsSinceInit();
        const delta = now - last_ns;
        last_ns = now;

        while (sdl3.events.poll()) |event| {
            switch (event) {
                .quit => quit = true,
                .terminating => quit = true,
                // .key_down => |keyboard| {
                //     switch (keyboard.key.?) {
                //         else => {}
                //     }
                // },
                else => {}
            } 
        }

        var cam_trans = zm.f32x4(0.0, 0.0, 0.0, 0.0);
        const move_speed = 0.01 * (@as(f32, @floatFromInt(delta)) / 1000000.0);
        const keys = sdl3.keyboard.getState();
        if (keys[@intFromEnum(sdl3.Scancode.w)]) {
            cam_trans[2] = cam_trans[2] - move_speed;
        }
        if (keys[@intFromEnum(sdl3.Scancode.s)]) {
            cam_trans[2] = cam_trans[2] + move_speed;
        }
        if (keys[@intFromEnum(sdl3.Scancode.a)]) {
            cam_trans[0] = cam_trans[0] - move_speed;
        }
        if (keys[@intFromEnum(sdl3.Scancode.d)]) {
            cam_trans[0] = cam_trans[0] + move_speed;
        }
        if (keys[@intFromEnum(sdl3.Scancode.q)]) {
            cam_trans[1] = cam_trans[1] + move_speed;
        }
        if (keys[@intFromEnum(sdl3.Scancode.e)]) {
            cam_trans[1] = cam_trans[1] - move_speed;
        }

        cam.translate(cam_trans);

        try graph.beginFrame(gpa, try frames.begin());
        const backbuffer = try graph.acquireBackbuffer(&swapchain) orelse {
            // Swapchain out of date: drop this frame, resize next iteration.
            try graph.cancelFrame();
            continue;
        };

        var pass = try graph.addRenderPass("cube");
        try pass.colorAttachment(backbuffer, .{ .load = .clear, .clear = .{ .float = .{ 0.05, 0.05, 0.08, 1 } } });
        try pass.useBuffer(try graph.importBuffer("vertices", &vertex_buffer), .vertex);
        try pass.execute(DrawData{
            .pipeline = &pipeline,
            .vbuf = &vertex_buffer,
            .ibuf = &index_buffer,
            .cam = &cam,
            .model = &cube_transform
        }, drawCube);

        try graph.addPresentPass(backbuffer);
        const result = try graph.execute();
        if (result.present) |p| if (p != .ok) {
            try swapchain.resize(screen_width, screen_height);
        };
    }
    try graph.waitIdle();
}
