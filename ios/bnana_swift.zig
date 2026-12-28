const std = @import("std");

// Keep the pinned Mob sources intact. Both iOS targets compile the same
// patched renderer, and a changed upstream hunk fails the build.
pub fn source(b: *std.Build, mob: []const u8, ios: []const u8, name: []const u8) std.Build.LazyPath {
    const original: std.Build.LazyPath = .{ .cwd_relative = b.fmt("{s}/ios/{s}", .{ mob, name }) };
    if (!std.mem.eql(u8, name, "MobRootView.swift")) return original;
    const patch = b.addSystemCommand(&.{ "/usr/bin/patch", "-s", "-f", "-F", "0", "-o" });
    const output = patch.addOutputFileArg("MobRootView.swift");
    patch.addFileArg(original);
    patch.addFileArg(.{ .cwd_relative = b.fmt("{s}/BnanaNavigation.patch", .{ios}) });
    return output;
}
