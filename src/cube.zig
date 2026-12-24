pub const Cube = @This();

const zm = @import("zmath");

// What should go here?
// A cube is really just a position and a color
// Can share all GPU resources and just has a unique model transform
//
// The cube pass owns all the GPU resources:
//  - vertices / vbuffer
//  - indices / ibuffer
//  - pipeline
//  - execution callback

transform: zm.Mat,
color: zm.F32x4,

pub fn init(transform: zm.Mat, color: zm.F32x4) Cube {
    const self = Cube {
        .transform = transform,
        .color = color
    };

    return self;
}

pub fn getTransform(self: *const Cube) *const zm.Mat {
    return &self.transform;
}

pub fn getColor(self: *const Cube) *const zm.F32x4 {
    return &self.color;
}
