const std = @import("std");
const framegraph = @import("framegraph");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const fg_dep = b.dependency("framegraph", .{ 
        .target = target, 
        .optimize = optimize,
        .windowing = false
    });
    const zmath_dep = b.dependency("zmath", .{ .target = target, .optimize = optimize });
    const sdl3_dep = b.dependency("sdl3", .{
        .target = target,
        .optimize = optimize
    });

    const zgui_dep = b.dependency("zgui", .{
        .target = target,
        .optimize = optimize,
        .shared = false,
        .with_implot = true
    });

    const shaders = framegraph.addSlangModule(b, .{
        .shaders = &.{
            .{ .name = "triangle", .source = b.path("shaders/triangle.slang") },
            .{ .name = "cube", .source = b.path("shaders/cube.slang") },
            .{ .name = "ui", .source = b.path("shaders/ui.slang") }
        },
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
                .{ .name = "sdl3", .module = sdl3_dep.module("sdl3")},
                .{ .name = "shaders", .module = shaders },
                .{ .name ="zgui", .module = zgui_dep.module("root")}
            },
        }),
    });
    exe.root_module.linkLibrary(zgui_dep.artifact("imgui"));

    // On macOS, re-sign with get-task-allow so Xcode can attach and capture Metal frames.
    const run = if (target.result.os.tag == .macos and b.graph.host.result.os.tag == .macos) run: {
        const sign = b.addSystemCommand(&.{
            "/bin/sh", "-ec",
            \\cp "$1" "$3"
            \\/usr/bin/codesign --force --sign - --entitlements "$2" "$3"
            ,
            "sign",
        });
        sign.setName("codesign voxel");
        sign.addArtifactArg(exe);
        sign.addFileArg(b.path("debug.entitlements"));
        const signed = sign.addOutputFileArg("voxel");
        // codesign reports "replacing existing signature" on stderr.
        _ = sign.captureStdErr(.{});
        b.getInstallStep().dependOn(&b.addInstallBinFile(signed, "voxel").step);

        const run = std.Build.Step.Run.create(b, "run voxel");
        run.addFileArg(signed);
        break :run run;
    } else run: {
        b.installArtifact(exe);
        break :run b.addRunArtifact(exe);
    };
    run.step.dependOn(b.getInstallStep());
    run.addPassthruArgs();
    b.step("run", "Run the app").dependOn(&run.step);
}
