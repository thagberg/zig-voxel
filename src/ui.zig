// TODO:
// * upload vertex and index buffers from imgui commandlists
// * find active textures for commandlist and bind them per draw

const UI = @This();

const std = @import("std");
const zgui = @import("zgui");
const fg = @import("framegraph");
const shaders = @import("shaders");

const TextureMap = std.AutoHashMap(@FieldType(zgui.TextureData, "tex_id"), *fg.Image);

pipeline_layout: fg.PipelineLayout,
shader_module: fg.Shader,
pipeline: fg.Pipeline,
sampler: fg.Sampler,

textures: TextureMap,

const TextureBinding = struct {
    id: @FieldType(zgui.TextureData, "tex_id"),
    image: fg.ImageHandle
};

pub fn init(device: *const fg.Device, rt_format: fg.Format, allocator: std.mem.Allocator) !UI {
    const textures: TextureMap = .init(allocator);

    var reflection = try fg.slang.Reflection.parse(allocator, shaders.ui.reflection_json);
    defer reflection.deinit();
    var derived = try fg.slang.deriveLayout(allocator, &.{&reflection}, .{});
    defer derived.deinit();
    var layout = try fg.PipelineLayout.init(device, allocator, derived.desc);
    var module = try fg.Shader.init(device, &shaders.ui.spirv);

    const pipeline = try fg.Pipeline.initGraphics(device, .{
        .layout = &layout,
        .vertex = .{ .shader = &module, .entry_point = "vsMain" },
        .vertex_layout = .{
            .buffers = &.{.{ .binding = 0, .stride = @sizeOf(zgui.DrawVert) }},
            .attributes = &.{
                .{ .location = 0, .format = .r32g32_sfloat, .offset = @offsetOf(zgui.DrawVert, "pos") },
                .{ .location = 1, .format = .r32g32_sfloat, .offset = @offsetOf(zgui.DrawVert, "uv")},
                .{ .location = 2, .format = .r8g8b8a8_unorm, .offset = @offsetOf(zgui.DrawVert, "color")}
            },
        },
        .rasterization = .{
            .cull_mode = .back,
            .front_face = .counter_clockwise
        },
        .fragment = .{ .shader = &module, .entry_point = "fsMain" },
        .color_targets = &.{.{ .format = rt_format }},
        .depth_stencil = .{ .format = .d32_sfloat },
        .name = "ui",
    });

    const sampler = try fg.Sampler.init(device, .{ 
        .address_u = .clamp_to_edge, 
        .address_v = .clamp_to_edge, 
        .address_w = .clamp_to_edge 
    });

    const self = UI{
        .pipeline_layout = layout,
        .shader_module = module,
        .pipeline = pipeline,
        .sampler = sampler,
        .textures = textures
    };

    
    return self;
}

pub fn deinit(self: *UI, device: *const fg.Device, allocator: std.mem.Allocator) void {
   self.pipeline.deinit(device);
   self.pipeline_layout.deinit(device);
   self.shader_module.deinit(device);
   self.sampler.deinit(device);

   var texture_iter = self.textures.iterator();
   while (texture_iter.next()) |tex_entry| {
        tex_entry.value_ptr.*.deinit(device);
        allocator.destroy(tex_entry.value_ptr.*);
   }
   self.textures.deinit();
}

pub fn addPass(
    self: *UI, 
    device: *fg.Device,
    graph: *fg.FrameGraph,
    rt: fg.ImageHandle, 
    depth: fg.ImageHandle,
    draw_data: zgui.DrawData,
    allocator: std.mem.Allocator) !void {

    // update textures if necessary
    for (0..@as(usize, @intCast(draw_data.textures.len))) |i| {
        var this_tex = draw_data.textures.items[i];
        switch (this_tex.status) {
            .ok => continue,
            .want_create => {
                const width = @as(u32, @intCast(this_tex.width));
                const height = @as(u32, @intCast(this_tex.height));
                const img = try allocator.create(fg.Image);
                errdefer allocator.destroy(img);
                img.* = try fg.Image.init(device, .{
                    .format = .r8g8b8a8_unorm,
                    .width = width,
                    .height = height,
                    .usage = .{ .sampled = true, .transfer_dst = true},
                    .name = "ui texture"
                });
                errdefer img.deinit(device);
                this_tex.tex_id = @enumFromInt(@intFromPtr(img));
                try self.textures.put(this_tex.tex_id, img);

                // upload the texture data
                // const pix_data = try allocator.alloc(u8, @as(usize, width) * height * 4);
                const pix_data = try graph.frameArena().alloc(u8, @as(usize, width) * height * 4);
                // errdefer allocator.destroy(pix_data);
                for (0..height) |row| {
                    const src = @as(usize, row) * width;
                    const dst = pix_data[row * width * 4 ..][0 .. width * 4];
                    // convert a8 data to rgba8
                    if (this_tex.format == .alpha8) {
                        for (0..width) |c| {
                            dst[c * 4 ..][0..4].* = . { 255, 255, 255, this_tex.pixels[src + c]};
                        }
                    } else {
                        @memcpy(dst, this_tex.pixels[src * 4 ..][0 .. width * 4]);
                    }
                }
                const img_ref = try graph.importImage("ui texture", img);
                _ = try graph.addUploadPass(
                    "upload ui texture", 
                    .{ .image = img_ref }, 
                    pix_data,
                    .{});

                this_tex.status = .ok;

            },
            .want_updates => {
                unreachable;
            },
            .want_destroy => {
                unreachable;
            },
            .destroyed => {
                unreachable;
            }
        }
    }

    var pass = try graph.addRenderPass("ui");

    try pass.colorAttachment(rt, .{
        .load = .load,
        .store = .store
    });
    try pass.depthStencilAttachment(depth, .{
        .load = .load,
        .store = .store
    });

    // find used textures
    var used: std.ArrayList(TextureBinding) = .empty;
    defer used.deinit(allocator);
    for (0..@intCast(draw_data.cmd_lists.len)) |i| {
        // draw_data.cmd_lists.items[i]
        const cmd_list = draw_data.cmd_lists.items[i];
        const cmd_buffers = cmd_list.getCmdBuffer();
        for (0..@intCast(cmd_list.getCmdBufferLength())) |j| {
            const cmd_buf = cmd_buffers[j];
            const ref = cmd_buf.texture_ref;
            const tex_id = if (ref.tex_data) |data| data.tex_id else ref.tex_id;
            const this_tex = self.textures.get(tex_id).?;
            const handle = try graph.importImage("ui texture", this_tex);
            try used.append(allocator, .{
                .id = tex_id,
                .image = handle
            });          
        }
    }

    // bind textures
    for (used.items) |i| {
        try pass.sample(i.image, .{ .fragment = true });
    }
   
// pub const TextureData = extern struct {
//     unique_id: c_int,
//     status: TextureStatus,
//     backend_user_data: ?*anyopaque,
//     tex_id: TextureIdent,
//     format: TextureFormat,
//     width: c_int,
//     height: c_int,
//     bytes_per_pixel: c_int,
//     pixels: [*]u8,
//     used_rect: TextureRect,
//     update_Rect: TextureRect,
//     updates: Vector(TextureRect),
//     unused_Frames: c_int,
//     ref_count: c_ushort,
//     use_colors: bool,
//     want_destroy_next_frame: bool,
// };
// fn Vector(comptime T: type) type {
//     return extern struct {
//         len: c_int,
//         capacity: c_int,
//         items: [*]T,
//     };
    

    // try pass.execute(DrawData{
    //     .pipeline = &self.pipeline,
    //     .vbuf = &self.vbuf,
    //     .ibuf = &self.ibuf,
    //     .model = drawcube.getTransform(),
    //     .cam = cam,
    //     .color = drawcube.getColor()
    // }, drawCube);
}
