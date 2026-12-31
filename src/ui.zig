// TODO:
// * upload vertex and index buffers from imgui commandlists
// * find active textures for commandlist and bind them per draw

const UI = @This();

const std = @import("std");
const zgui = @import("zgui");
const zm = @import("zmath");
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

    var pass = try graph.addRenderPass("ui");

    try pass.colorAttachment(rt, .{
        .load = .load,
        .store = .store
    });
    try pass.depthStencilAttachment(depth, .{
        .load = .load,
        .store = .store
    });


    // bind textures
    for (used.items) |i| {
        try pass.sample(i.image, .{ .fragment = true });
    }

    try pass.execute(DrawData {
        .pipeline = &self.pipeline,
        .sampled = used.items,
        .internal_draw_data = draw_data,
        .sampler = &self.sampler
    }, drawUi);
}

const DrawData = struct {
    pipeline: *const fg.Pipeline, 
    // scale: [2]f32,
    // translate: [2]f32,
    sampled: []const TextureBinding,
    internal_draw_data: zgui.DrawData,
    sampler: *fg.Sampler
};

const Transform = struct {
    scale: [2]f32,
    translate: [2]f32
};

// struct Transform {
//     float2 scale;     // display coordinates → clip space
//     float2 translate;
// };
// [[vk::push_constant]] Transform transform;

fn drawUi(draw_data: DrawData, pc: *fg.PassContext) !void {
   pc.cmd.bindPipeline(draw_data.pipeline); 
   const scale: [2]f32 = .{ 
       2 / draw_data.internal_draw_data.display_size[0], 
       2 / draw_data.internal_draw_data.display_size[1]
   };
   const constants = try pc.cmd.uniform(Transform{
        .scale = scale,
        .translate = .{
            -1 - draw_data.internal_draw_data.display_pos[0] * scale[0],
            -1 - draw_data.internal_draw_data.display_pos[1] * scale[1]
        }
   });
   pc.cmd.pushBindings(&.{ .{ .binding = 0, .resource = .{ .uniform_buffer = constants } }});

   for (0..@intCast(draw_data.internal_draw_data.cmd_lists.len)) |i| {
       const list = draw_data.internal_draw_data.cmd_lists.items[i];
       const cmd_buffers = list.getCmdBuffer();
       if (cmd_buffers.len == 0) {
           continue;
       }
       const vdata = list.getVertexBuffer();
       const idata = list.getIndexBuffer();
       if (vdata.len == 0 or idata.len == 0) {
           continue;
       }
       const vbuf = try pc.cmd.uploadBytes(std.mem.sliceAsBytes(vdata), @alignOf(zgui.DrawVert));
       const ibuf = try pc.cmd.uploadBytes(std.mem.sliceAsBytes(idata), @alignOf(zgui.DrawIdx));
       pc.cmd.bindVertexBuffers(0, &.{ .{ .buffer = vbuf.buffer, .offset = vbuf.offset }});
       pc.cmd.bindIndexBuffer(ibuf.buffer, ibuf.offset, if (@sizeOf(zgui.DrawIdx) == 2) .uint16 else .uint32);

       for (0..cmd_buffers.len) |j| {
            const cmd = cmd_buffers[j];

            const ref = cmd.texture_ref;
            const tex_id = if (ref.tex_data) |data| data.tex_id else ref.tex_id;
            const sampled_image = for (draw_data.sampled) |k| {
                if (k.id == tex_id) {
                    break k.image;
                }            
            } else unreachable;
            pc.cmd.pushBindings(&.{
                .{ .binding = 0, .resource = .{ .sampled_image = pc.image(sampled_image).view }},
                .{ .binding = 1, .resource = .{ .sampler = draw_data.sampler }}
            });
            pc.cmd.drawIndexed(@intCast(cmd.elem_count), 1, @intCast(cmd.idx_offset), @intCast(cmd.vtx_offset), 0);
       }
   }

    // for (0..@intCast(draw_data.cmd_lists.len)) |i| {
    //     // draw_data.cmd_lists.items[i]
    //     const cmd_list = draw_data.cmd_lists.items[i];
    //     const cmd_buffers = cmd_list.getCmdBuffer();
    //     for (0..@intCast(cmd_list.getCmdBufferLength())) |j| {
    //         const cmd_buf = cmd_buffers[j];
    //         const ref = cmd_buf.texture_ref;
    //         const tex_id = if (ref.tex_data) |data| data.tex_id else ref.tex_id;
    //         const this_tex = self.textures.get(tex_id).?;
    //         const handle = try graph.importImage("ui texture", this_tex);
    //         try used.append(allocator, .{
    //             .id = tex_id,
    //             .image = handle
    //         });          
    //     }
    // }
}

// fn drawCube(draw_data: DrawData, pc: *fg.PassContext) !void {
//     pc.cmd.bindPipeline(draw_data.pipeline);
//     pc.cmd.bindVertexBuffers(0, &.{.{ .buffer = draw_data.vbuf}});
//     pc.cmd.bindIndexBuffer(draw_data.ibuf, 0, .uint16);
//     const constants = try pc.cmd.uniform(Uniform{
//         .model = draw_data.model.*,
//         .view = draw_data.cam.get_view(),
//         .proj = draw_data.cam.get_proj(),
//         .color = draw_data.color.*
//     });
//     pc.cmd.pushBindings(&.{.{ .binding = 0, .resource = .{ .uniform_buffer = constants } }});
//     pc.cmd.drawIndexed(36, 1, 0, 0, 0);
// }
