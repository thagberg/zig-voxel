const std = @import("std");
const sdl3 = @import("sdl3");
const zgui = @import("zgui");

pub fn fromSdl(event: sdl3.events.Keyboard) zgui.Key {
    // SDL reports keypad keys as ordinary digits by default, so use the scancode.
    if (event.scancode) |code| switch (code) {
        .kp_0 => return .keypad_0,
        .kp_1 => return .keypad_1,
        .kp_2 => return .keypad_2,
        .kp_3 => return .keypad_3,
        .kp_4 => return .keypad_4,
        .kp_5 => return .keypad_5,
        .kp_6 => return .keypad_6,
        .kp_7 => return .keypad_7,
        .kp_8 => return .keypad_8,
        .kp_9 => return .keypad_9,
        .kp_period => return .keypad_decimal,
        .kp_divide => return .keypad_divide,
        .kp_multiply => return .keypad_multiply,
        .kp_minus => return .keypad_subtract,
        .kp_plus => return .keypad_add,
        .kp_enter => return .keypad_enter,
        .kp_equals => return .keypad_equal,
        else => {},
    };

    return fromKeycode(event.key orelse return .none);
}

fn fromKeycode(key: sdl3.keycode.Keycode) zgui.Key {
    @setEvalBranchQuota(100_000);
    return switch (key) {
        // Names that differ.
        .return_key => .enter,
        .backspace => .back_space,
        .left => .left_arrow,
        .right => .right_arrow,
        .up => .up_arrow,
        .down => .down_arrow,
        .left_gui => .left_super,
        .right_gui => .right_super,
        .equals => .equal,
        .backslash => .back_slash,
        .grave => .grave_accent,
        .num_lock_clear => .num_lock,
        .application => .menu,
        .ac_back => .app_back,
        .ac_forward => .app_forward,
        _ => .none,
        // Everything else: same name, or func1 -> f1.
        inline else => |k| comptime blk: {
            const name = @tagName(k);
            const target = if (std.mem.startsWith(u8, name, "func")) "f" ++ name[4..] else name;
            break :blk if (@hasField(zgui.Key, target)) @field(zgui.Key, target) else .none;
        },
    };
}
