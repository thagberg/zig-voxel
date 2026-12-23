pub const Camera = @This();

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
    return zm.perspectiveFovRh(self.fov_y, self.aspect, self.near, self.far);
}
