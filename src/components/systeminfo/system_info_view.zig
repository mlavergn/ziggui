//! A `SystemReport` as columned forms: `VideoInfoView` (how the window draws
//! and the media player), `AudioInfoView` (the output in use and the
//! devices), and `SystemInfoView`, both in one form, an app's "System Info"
//! sheet's body.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_system_info_view);
const renderer = @import("renderer");
const views = @import("views");

/// Builds the form's rows.
const Rows = struct {
    const Self = @This();

    /// A row: its label and a selectable value ("Unknown" for an empty one).
    ///
    /// - `label`: the label, its colon included.
    /// - `value`: the value.
    /// - Returns: the row.
    fn row(label: []const u8, value: []const u8) views.View {
        return views.LabeledContent(label, views.Text(views.DisplayText.clean(views.BuildScope.shared().allocator(), views.SystemReport.orUnknown(value))).textSelection(.enabled));
    }

    /// The audio devices, one a line, the system's default marked.
    ///
    /// - `report`: the report.
    /// - Returns: the lines, or "None listed".
    fn devices(report: *const views.SystemReport) views.View {
        const allocator = views.BuildScope.shared().allocator();
        if (report.audio_outputs.len == 0) return views.Text("None listed").foregroundStyle(views.BuildScope.shared().tokens().secondary_label);
        var lines: std.ArrayList(views.View) = .empty;
        for (report.audio_outputs) |output| {
            const line = allocator.print("{s}{s}", .{ output.name, output.defaultMark() }) catch @panic("oom");
            lines.append(allocator, views.Text(views.DisplayText.clean(allocator, line)).textSelection(.enabled)) catch @panic("oom");
        }
        return views.StackBuilder.fromSlice(.vertical, 4, .leading, lines.items);
    }

    /// The drawing section: the renderer, the graphics driver, the GPU and its
    /// driver's version.
    ///
    /// - `report`: the report.
    /// - Returns: the section.
    fn graphics(report: *const views.SystemReport) views.View {
        return views.Section(.{
            Self.row("Renderer:", report.renderer.label()),
            Self.row("Graphics driver:", report.graphics_driver),
            Self.row("GPU:", report.gpu),
            Self.row("GPU driver version:", report.gpu_driver_version),
        });
    }

    /// The player section: the media player and its version.
    ///
    /// - `report`: the report.
    /// - Returns: the section.
    fn player(report: *const views.SystemReport) views.View {
        return views.Section(.{
            Self.row("Player:", report.playerName()),
            Self.row("Player version:", report.player_version),
        });
    }

    /// The audio section: the output in use and every device.
    ///
    /// - `report`: the report.
    /// - `audio_output`: the output in use (its id), or null for the system default.
    /// - Returns: the section.
    fn audio(report: *const views.SystemReport, audio_output: ?[]const u8) views.View {
        const output = report.outputName(audio_output) orelse
            views.BuildScope.shared().allocator().print("{s}{s}", .{ audio_output.?, views.SystemReport.not_connected }) catch @panic("oom");
        return views.Section(.{
            Self.row("Audio output:", output),
            views.LabeledContent("Audio devices:", Self.devices(report)),
        });
    }
};

/// A `SystemReport` as a columned form: the renderer, the graphics driver,
/// the GPU and its driver's version; the player and its version; the output
/// a player plays through and every audio device. Values are selectable, so
/// they can be copied; `SystemReport.text` gives the whole report as lines.
///
/// - `report`: what `SystemInfo.report` found; it must outlive the frame.
/// - `audio_output`: the output the app's player plays through (its id), or null for the system default.
/// - Returns: the form.
pub fn SystemInfoView(report: *const views.SystemReport, audio_output: ?[]const u8) views.View {
    return views.Form(.{ Rows.graphics(report), Rows.player(report), Rows.audio(report, audio_output) });
}

/// The video half of a `SystemReport` as a columned form: the renderer, the
/// graphics driver, the GPU and its driver's version; the player and its version.
///
/// - `report`: what `SystemInfo.report` found; it must outlive the frame.
/// - Returns: the form.
pub fn VideoInfoView(report: *const views.SystemReport) views.View {
    return views.Form(.{ Rows.graphics(report), Rows.player(report) });
}

/// The audio half of a `SystemReport` as a columned form: the output a player
/// plays through and every audio device, the system's default marked.
///
/// - `report`: what `SystemInfo.report` found; it must outlive the frame.
/// - `audio_output`: the output the player plays through (its id), or null for the system default.
/// - Returns: the form.
pub fn AudioInfoView(report: *const views.SystemReport, audio_output: ?[]const u8) views.View {
    return views.Form(.{Rows.audio(report, audio_output)});
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "the system info view draws a report" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const outputs = [_]views.AudioOutput{.{ .id = "spk", .name = "Speakers", .is_default = true }};
    const report: views.SystemReport = .{ .renderer = .software, .graphics_driver = "opengl", .audio_outputs = &outputs };
    window.begin(renderer.MacosTheme.light);
    const info_views = [_]views.View{ SystemInfoView(&report, null), VideoInfoView(&report), AudioInfoView(&report, "spk") };
    window.end();
    for (info_views) |view| {
        var frame = try window.render(view, 480, 360);
        frame.deinit();
    }
}
