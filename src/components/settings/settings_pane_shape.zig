//! The shape every Settings pane takes, checked at compile time.

const std = @import("std");
const log = std.log.scoped(.ziggui_settings_pane_shape);
const views = @import("views");

/// The shape a Settings pane takes, so an app learns one and has them all:
/// a struct the app owns at a stable address with `settings` (a pointer to
/// the value it saves), `on_change` (a `?Callback`, called after a choice
/// changed the settings) and `defaults` (what Restore Defaults puts back),
/// and the methods `section` (its rows as one `Section` of a page's `Form`),
/// `page` (a whole page, ending in Restore Defaults), `tab` (the page as a
/// `Settings` tab) and `restoreDefaults`. An app's own pane can be checked
/// against it too.
pub const SettingsPaneShape = struct {
    const Self = @This();

    /// Fails the compile, naming what is missing, unless `Pane` has the shape.
    ///
    /// - `Pane`: the pane's type.
    pub fn check(comptime Pane: type) void {
        comptime {
            for (.{ "settings", "on_change", "defaults" }) |field| {
                if (!@hasField(Pane, field)) @compileError(@typeName(Pane) ++ " has no field " ++ field);
            }
            const Settings = @typeInfo(@FieldType(Pane, "settings")).pointer.child;
            if (@FieldType(Pane, "defaults") != Settings) @compileError(@typeName(Pane) ++ ".defaults is not the settings' type");
            if (@FieldType(Pane, "on_change") != ?views.Callback) @compileError(@typeName(Pane) ++ ".on_change is not a ?Callback");
            Self.expectMethod(Pane, "section", fn (*Pane) views.View);
            Self.expectMethod(Pane, "page", fn (*Pane) views.View);
            Self.expectMethod(Pane, "tab", fn (*Pane) views.Tab);
            Self.expectMethod(Pane, "restoreDefaults", fn (*Pane) void);
        }
    }

    /// Fails the compile unless `Pane` declares `name` with type `Method`.
    ///
    /// - `Pane`: the pane's type.
    /// - `name`: the method's name.
    /// - `Method`: the type it must have.
    fn expectMethod(comptime Pane: type, comptime name: []const u8, comptime Method: type) void {
        if (!@hasDecl(Pane, name)) @compileError(@typeName(Pane) ++ " has no method " ++ name);
        if (@TypeOf(@field(Pane, name)) != Method) @compileError(@typeName(Pane) ++ "." ++ name ++ " is not a " ++ @typeName(Method));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
