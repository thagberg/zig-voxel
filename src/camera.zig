pub const Camera = @This();

const zm = @import("zmath");

position: zm.F32x4,
look: zm.F32x4,
up: zm.F32x4,

pub fn init(position: zm.F32x4, look: zm.F32x4, up: zm.F32x4) Camera {
   const self: Camera = .{
        .position = position,
        .look = look,
        .up = up
   };

   return self;
}

pub fn get_view(self: *const Camera) zm.Mat {
    const view = zm.lookAtRh(self.position, self.look, self.up);
    return view;
}
