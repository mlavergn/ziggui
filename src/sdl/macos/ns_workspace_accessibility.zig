//! The macOS accessibility display options `App.accessibilityReduceMotion`
//! follows: NSWorkspace's `accessibilityDisplayShouldReduceMotion`, read as
//! the loop starts and again on each
//! `NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification`.

const std = @import("std");
const log = std.log.scoped(.ziggui_ns_workspace_accessibility);
const mod = @import("module.zig");
const sdl = @import("../module.zig");

/// NSWorkspace's Reduce Motion, published into `App.accessibilityReduceMotion`
/// and kept current: an observer on the workspace's notification center
/// reads it again whenever System Settings changes a display option, so a
/// frame never asks AppKit.
pub const NsWorkspaceAccessibility = struct {
    const Self = @This();

    /// What NSWorkspace posts as a display option changes
    /// (`NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification`'s value).
    const changed_notification = "NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification";

    /// The observer, once `start` registered it; kept for the process.
    var observer: mod.Id = null;

    /// Reads Reduce Motion and follows it from now on; once for the process.
    pub fn start() void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        if (observer != null) return;
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        const workspace = Self.sharedWorkspace();
        if (workspace == null) return log.info("no shared workspace: Reduce Motion is not followed", .{});
        Self.publish(workspace);
        const class = mod.ObjectiveC.defineClass("ZigguiAccessibilityObserver", "NSObject", &.{
            .{ .selector = "displayOptionsChanged:", .implementation = @ptrCast(&Self.displayOptionsChanged), .types = "v@:@" },
        });
        if (class == null) return log.info("no observer class: Reduce Motion is read once", .{});
        observer = mod.ObjectiveC.new("ZigguiAccessibilityObserver");
        const center = mod.ObjectiveC.send(mod.Id, workspace, "notificationCenter", .{});
        mod.ObjectiveC.send(void, center, "addObserver:selector:name:object:", .{ observer, mod.ObjectiveC.selectorNamed("displayOptionsChanged:"), mod.ObjectiveC.string(changed_notification), @as(mod.Id, null) });
    }

    /// `[NSWorkspace sharedWorkspace]`.
    ///
    /// - Returns: the workspace, or nil.
    fn sharedWorkspace() mod.Id {
        return mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSWorkspace"), "sharedWorkspace", .{});
    }

    /// Reads Reduce Motion and hands it to the app, which wakes the loop on a change.
    ///
    /// - `workspace`: the shared workspace.
    fn publish(workspace: mod.Id) void {
        const reduce = mod.ObjectiveC.send(u8, workspace, "accessibilityDisplayShouldReduceMotion", .{}) != 0;
        sdl.App.setAccessibilityReduceMotion(reduce);
    }

    /// `-[ZigguiAccessibilityObserver displayOptionsChanged:]`: a display
    /// option changed (Reduce Motion among them): reads it again.
    ///
    /// - `receiver`: the observer; unused.
    /// - `selector`: the selector; unused.
    /// - `notification`: the `NSNotification`; unused.
    fn displayOptionsChanged(receiver: mod.Id, selector: mod.Id, notification: mod.Id) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = notification;
        Self.publish(Self.sharedWorkspace());
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "workspace accessibility publishes what AppKit reads" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const workspace = NsWorkspaceAccessibility.sharedWorkspace();
    try std.testing.expect(workspace != null);
    const reduce = mod.ObjectiveC.send(u8, workspace, "accessibilityDisplayShouldReduceMotion", .{}) != 0;
    defer sdl.App.setAccessibilityReduceMotion(false);
    NsWorkspaceAccessibility.publish(workspace);
    try std.testing.expectEqual(reduce, sdl.App.accessibilityReduceMotion());
}
