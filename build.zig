const std = @import("std");
const framegraph = @import("framegraph");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const fg_dep = b.dependency("framegraph", .{ .target = target, .optimize = optimize });
    const zmath_dep = b.dependency("zmath", .{ .target = target, .optimize = optimize });

    const shaders = framegraph.addSlangModule(b, .{
        .shaders = &.{.{ .name = "triangle", .source = b.path("shaders/triangle.slang") }},
        .optimize = optimize,
    });

    const exe = b.addExecutable(.{
        .name = "voxel",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "framegraph", .module = fg_dep.module("framegraph") },
                .{ .name = "zmath", .module = zmath_dep.module("root") },
                .{ .name = "shaders", .module = shaders },
            },
        }),
    });
    b.installArtifact(exe);

    const run = b.addRunArtifact(exe);
    run.step.dependOn(b.getInstallStep());
    run.addPassthruArgs();
    b.step("run", "Run the app").dependOn(&run.step);
}
