const std = @import("std");
const builtin = @import("builtin");
const fg = @import("framegraph");
const shaders = @import("shaders");
const zm = @import("zmath");
const sdl3 = @import("sdl3");
const camera = @import("camera.zig");
const cube = @import("cube.zig");
const cube_pass = @import("CubePass.zig");
const zgui = @import("zgui");
const ui = @import("ui.zig");
const gui_keys = @import("gui_keys.zig");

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
    // SDL only sends text_input events (typing into ImGui fields) after this.
    try sdl3.keyboard.startTextInput(window);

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

    const grid: [4][4][4]u8 = .{
        .{
            .{1, 1, 1, 1},
            .{1, 1, 1, 1},
            .{1, 1, 1, 1},
            .{1, 1, 1, 1}
        },
        .{
            .{0, 0, 0, 0},
            .{0, 0, 2, 0},
            .{0, 0, 0, 0},
            .{0, 0, 0, 0}
        },
        .{
            .{0, 0, 0, 0},
            .{3, 3, 2, 0},
            .{0, 0, 0, 0},
            .{0, 0, 0, 0}
        },
        .{
            .{0, 0, 0, 0},
            .{0, 0, 2, 0},
            .{0, 0, 0, 0},
            .{0, 0, 0, 0}
        }
    };

    var cubes: std.ArrayList(cube.Cube) = .empty;
    defer cubes.deinit(gpa);
    for (0..grid.len) |i| {
        for (0..grid[i].len) |j| {
            for (0..grid[i][j].len) |k| {
                const cube_type = grid[i][j][k];
                var color: zm.F32x4 = undefined;
                var fill = false;
                switch (cube_type) {
                    1 => {
                        color = zm.f32x4(0.0, 1.0, 0.0, 1.0);
                        fill = true;
                    },
                    2 => {
                        color = zm.f32x4(0.0, 0.0, 1.0, 1.0);
                        fill = true;
                    },
                    3 => {
                        color = zm.f32x4(1.0, 0.0, 0.0, 1.0);
                        fill = true;
                    },
                    else => {}
                }
                if (fill) {
                    const transform = zm.translation(
                        @as(f32, @floatFromInt(k)) * 1.0, 
                        @as(f32, @floatFromInt(i)) * 1.0, 
                        @as(f32, @floatFromInt(j)) * 1.0
                    );
                    const new_cube = cube.init(transform, color);
                    try cubes.append(gpa, new_cube);
                }
            }
        }
    }

    var cam = camera.init(
        zm.f32x4(0.0, 0.0, 2.0, 1.0),
        zm.f32x4(0.0, 0.0, -1.0, 1.0),
        zm.f32x4(0.0, 1.0, 0.0, 0.0),
        std.math.degreesToRadians(90.0),
        @as(f32, @floatFromInt(screen_width)) / @as(f32, @floatFromInt(screen_height)),
        0.01,
        1000.0
    );

    var cube_render = try cube_pass.init(&device, swapchain.format, gpa);
    defer cube_render.deinit(&device);

    var frames = try fg.FrameResources.init(gpa, &device, .{});
    defer frames.deinit();
    var graph = try fg.FrameGraph.init(gpa, &device, .{});
    defer graph.deinit();

    zgui.init(gpa);
    defer zgui.deinit();
    const io = zgui.io;
    io.setDisplaySize(screen_width, screen_height);
    // _ = io.addFontFromFile("content/Roboto-Medium.ttf", 12.0);
    io.setBackendFlags(.{.renderer_has_textures = true});

    var ui_render = try ui.init(&device, swapchain.format, gpa);
    defer ui_render.deinit(&device, gpa);

    var last_ns = sdl3.timer.getNanosecondsSinceInit();
    var quit = false;
    var ui_open = true;
    while (!quit) {
        const now = sdl3.timer.getNanosecondsSinceInit();
        const delta = now - last_ns;
        last_ns = now;

        while (sdl3.events.poll()) |event| {
            switch (event) {
                .quit => quit = true,
                .terminating => quit = true,
                .mouse_motion => |m| {
                    io.addMousePositionEvent(m.x, m.y);
                },
                .mouse_button_down, .mouse_button_up => |mb| {
                    const button: ?zgui.MouseButton = switch (mb.button) {
                        .left => .left,
                        .right => .right,
                        .middle => .middle,
                        else => null
                    };
                    if (button) |b| {
                        io.addMousePositionEvent(mb.x, mb.y);
                        io.addMouseButtonEvent(b, mb.down);
                    }
                },
                .mouse_wheel => |mw| {
                    io.addMouseWheelEvent(-mw.scroll_x, mw.scroll_y);
                },
                .window_mouse_leave => {
                    io.addMousePositionEvent(
                        -std.math.floatMax(f32),
                        -std.math.floatMax(f32)
                    );
                },
                .key_down, .key_up => |k| {
                    io.addKeyEvent(.mod_ctrl, k.mod.left_control or k.mod.right_control);
                    io.addKeyEvent(.mod_shift, k.mod.left_shift or k.mod.right_shift);
                    io.addKeyEvent(.mod_alt, k.mod.left_alt or k.mod.right_alt);
                    io.addKeyEvent(.mod_super, k.mod.left_gui or k.mod.right_gui);

                    const key = gui_keys.fromSdl(k);
                    if (key != .none) io.addKeyEvent(key, k.down);
                },
                .text_input => |t| io.addInputCharactersUTF8(t.text.ptr),
                // .key_down => |keyboard| {
                //     switch (keyboard.key.?) {
                //         else => {}
                //     }
                // },
                else => {}
            } 
        }

        io.setDeltaTime(@max(@as(f32, @floatFromInt(delta)) / std.time.ns_per_s, 0.0001));
        zgui.newFrame();
        if (ui_open) {
            zgui.showDemoWindow(&ui_open);
        }
        zgui.endFrame();
        zgui.render();
        const ui_drawdata = zgui.getDrawData();
        // zgui.createDrawList();

        var cam_trans = zm.f32x4(0.0, 0.0, 0.0, 0.0);
        var cam_rot = [3]f32{ 0.0, 0.0, 0.0 };
        const move_speed = 0.01 * (@as(f32, @floatFromInt(delta)) / 1000000.0);
        const look_speed = 0.003 * (@as(f32, @floatFromInt(delta)) / 1000000.0);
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
        if (keys[@intFromEnum(sdl3.Scancode.up)]) {
            cam_rot[0] = look_speed;
        }
        if (keys[@intFromEnum(sdl3.Scancode.down)]) {
            cam_rot[0] = -look_speed;
        }
        if (keys[@intFromEnum(sdl3.Scancode.left)]) {
            cam_rot[1] = look_speed;
        }
        if (keys[@intFromEnum(sdl3.Scancode.right)]) {
            cam_rot[1] = -look_speed;
        }

        cam.translate(cam_trans);
        cam.rotate(cam_rot);

        try graph.beginFrame(gpa, try frames.begin());
        const backbuffer = try graph.acquireBackbuffer(&swapchain) orelse {
            // Swapchain out of date: drop this frame, resize next iteration.
            try graph.cancelFrame();
            continue;
        };

        const extent = graph.backbufferExtent().?;
        const depth = try graph.createImage("depth", .{
            .format = .d32_sfloat,
            .width = extent.width,
            .height = extent.height
        });

        var clear = try graph.addRenderPass("clear");
        try clear.colorAttachment(backbuffer, .{
            .load = .clear,
            .clear = .{ .float = .{ 0.05, 0.05, 0.08, 1.0 }},
        });
        try clear.depthStencilAttachment(depth, .{ .load = .clear });

        for (0..cubes.items.len) |i| {
            var pass = try graph.addRenderPass("cube");
            try cube_render.fillRenderPass(&pass, backbuffer, depth, &cubes.items[i], &cam);
        }

        try ui_render.addPass(&device, &graph, backbuffer, depth, ui_drawdata, gpa); 

        try graph.addPresentPass(backbuffer);
        const result = try graph.execute();
        if (result.present) |p| if (p != .ok) {
            try swapchain.resize(screen_width, screen_height);
        };
    }
    try graph.waitIdle();
}
