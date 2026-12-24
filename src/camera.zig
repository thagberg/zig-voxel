pub const Camera = @This();

const std = @import("std");
const zm = @import("zmath");

position: zm.F32x4,
look: zm.F32x4,
up: zm.F32x4,
fov_y: f32,
aspect: f32,
near: f32,
far: f32,

pub fn init(position: zm.F32x4, look: zm.F32x4, up: zm.F32x4, fov_y: f32, aspect: f32, near: f32, far: f32) Camera {
   const self: Camera = .{
        .position = position,
        .look = look,
        .up = up,
        .fov_y = fov_y,
        .aspect = aspect,
        .near = near,
        .far = far
   };

   return self;
}

pub fn get_view(self: *const Camera) zm.Mat {
    const view = zm.lookAtRh(self.position, self.look, self.up);
    return view;
}

pub fn get_proj(self: *const Camera) zm.Mat {
    var proj =  zm.perspectiveFovRh(self.fov_y, self.aspect, self.near, self.far);
    proj[1][1] = -proj[1][1];
    return proj;
}

pub fn translate(self: *Camera, trans: zm.F32x4) void {
    // std.debug.print("Moving camera: {f}, {f}, {f}\n", .{trans[0], trans[1], trans[2]});
    self.position = self.position + trans;
}
