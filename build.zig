const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const Linkage = enum { static, dynamic, both };
    const linkage = b.option(Linkage, "linkage", "Library linkage: static, dynamic, or both") orelse .static;
    const is_windows = target.result.os.tag == .windows;

    // Precompiled libzhtml & libzcss directories for tests / Windows dynamic DLL builds
    const zhtml_lib_dir = b.option([]const u8, "zhtml-lib-dir", "Directory containing precompiled libzhtml.{a,lib,so}");
    const zcss_lib_dir = b.option([]const u8, "zcss-lib-dir", "Directory containing precompiled libzcss.{a,lib,so}");

    const zdom_mod = b.addModule("zdom", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib_step = b.step("lib", "Build libzdom C-ABI library");
    const build_static = linkage == .static or linkage == .both;
    const build_dynamic = linkage == .dynamic or linkage == .both;

    var static_lib_for_test: ?*std.Build.Step.Compile = null;

    if (build_static) {
        const mod = b.createModule(.{
            .root_source_file = b.path("src/c_api.zig"),
            .target = target,
            .optimize = optimize,
            .pic = true,
        });
        const lib = b.addLibrary(.{
            .name = if (is_windows and linkage == .both) "zdom_static" else "zdom",
            .linkage = .static,
            .root_module = mod,
        });
        lib.installHeader(b.path("include/zdom.h"), "zdom.h");
        const inst = b.addInstallArtifact(lib, .{});
        lib_step.dependOn(&inst.step);
        b.getInstallStep().dependOn(&inst.step);
        static_lib_for_test = lib;
    }

    if (build_dynamic) {
        const mod = b.createModule(.{
            .root_source_file = b.path("src/c_api.zig"),
            .target = target,
            .optimize = optimize,
            .pic = true,
            .link_libc = true,
        });
        if (is_windows) {
            if (zhtml_lib_dir) |d| {
                mod.addLibraryPath(.{ .cwd_relative = d });
                mod.linkSystemLibrary("zhtml", .{});
            }
            if (zcss_lib_dir) |d| {
                mod.addLibraryPath(.{ .cwd_relative = d });
                mod.linkSystemLibrary("zcss", .{});
            }
        }
        const lib = b.addLibrary(.{
            .name = "zdom",
            .linkage = .dynamic,
            .root_module = mod,
        });
        lib.installHeader(b.path("include/zdom.h"), "zdom.h");
        const inst = b.addInstallArtifact(lib, .{});
        lib_step.dependOn(&inst.step);
        b.getInstallStep().dependOn(&inst.step);
    }

    // 5-layer test suite (links precompiled libzhtml.a + libzcss.a)
    const test_step = b.step("test", "Run all 5 layers of the z-dom test suite");

    const html_dir = zhtml_lib_dir orelse "../z-html/zig-out/lib";
    const css_dir = zcss_lib_dir orelse "../z-css/zig-out/lib";
    const html_archive = b.fmt("{s}/libzhtml.a", .{html_dir});
    const css_archive = b.fmt("{s}/libzcss.a", .{css_dir});

    const test_files = [_][]const u8{
        "tests/document_test.zig",
        "tests/selectors_test.zig",
        "tests/style_test.zig",
        "tests/events_test.zig",
        "tests/wpt_dom_test.zig",
        "tests/wpt_dom_nodes_test.zig",
        "tests/wpt_events_test.zig",
        "tests/wpt_observers_test.zig",
        "tests/wpt_cssom_state_test.zig",
        "tests/wpt_range_shadow_test.zig",
    };

    for (test_files) |tf| {
        const t_mod = b.createModule(.{
            .root_source_file = b.path(tf),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "zdom", .module = zdom_mod }},
        });
        t_mod.addObjectFile(.{ .cwd_relative = html_archive });
        t_mod.addObjectFile(.{ .cwd_relative = css_archive });
        const t = b.addTest(.{ .root_module = t_mod });
        const run_t = b.addRunArtifact(t);
        test_step.dependOn(&run_t.step);
    }

    // Layer 5: C-ABI integration test (-Wall -Wextra -Werror)
    const c_test_step = b.step("test-c", "Run C-ABI integration test");
    const c_static = static_lib_for_test orelse blk: {
        const mod = b.createModule(.{
            .root_source_file = b.path("src/c_api.zig"),
            .target = target,
            .optimize = optimize,
            .pic = true,
        });
        break :blk b.addLibrary(.{
            .name = "zdom",
            .linkage = .static,
            .root_module = mod,
        });
    };

    const c_exe_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    c_exe_mod.addCSourceFile(.{
        .file = b.path("tests/c_abi_test.c"),
        .flags = &.{ "-std=c11", "-Wall", "-Wextra", "-Werror" },
    });
    c_exe_mod.addIncludePath(b.path("include"));
    c_exe_mod.linkLibrary(c_static);
    c_exe_mod.addObjectFile(.{ .cwd_relative = html_archive });
    c_exe_mod.addObjectFile(.{ .cwd_relative = css_archive });
    if (!is_windows) c_exe_mod.linkSystemLibrary("m", .{});

    const c_exe = b.addExecutable(.{
        .name = "zdom_c_abi_test",
        .root_module = c_exe_mod,
    });
    const run_c = b.addRunArtifact(c_exe);
    c_test_step.dependOn(&run_c.step);
    test_step.dependOn(&run_c.step);
}
