//! The Media Audio section's live microphone card (`MicrophoneDemo`).

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_microphone_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The Media Audio panel's live microphone card: an `AudioInput` read each
/// frame as the card builds, or tapped on the audio thread and shown by a
/// `TimelineView`, with how much it heard and how loud. Nothing opens
/// until Start is pressed, so the gallery asks for the microphone only then.
pub const MicrophoneDemo = struct {
    const Self = @This();

    /// The card's names, for its names line and the search index.
    pub const names = "ziggui.AudioInput · ziggui.AudioInputTap";
    /// The feed's rate: wideband speech, as a call carries it.
    const sample_rate = 16_000;
    /// How often the tapped feed's line is redrawn, in milliseconds.
    const tap_refresh_ms = 100;
    /// The way-in picker's titles: read each frame, or tapped.
    const mode_titles = [_][]const u8{ "Read Each Frame", "Tap" };

    /// The feed, at this card's address while it runs.
    input: ziggui.AudioInput,
    /// Which way in: 0 read each frame, 1 tapped.
    mode: ziggui.State(i64),
    /// Samples read since Start (read each frame).
    read_count: u64 = 0,
    /// The loudest sample the last frame read, 0 to 32767.
    read_peak: u32 = 0,
    /// Samples the tap was handed since Start, on the audio thread.
    tapped_count: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),
    /// The loudest sample the tap was handed since its line last drew.
    tapped_peak: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    /// Constructs the card, stopped.
    ///
    /// - `allocator`: allocator for the picker's state; must outlive the card.
    /// - Returns: the card.
    pub fn init(allocator: std.mem.Allocator) Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const self = Self{
            .input = ziggui.AudioInput.init(sample_rate),
            .mode = ziggui.State(i64).init(allocator, 0),
        };
        return self;
    }

    /// Stops the feed.
    ///
    /// - `self`: the card.
    pub fn deinit(self: *Self) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        self.input.deinit();
        self.mode.deinit();
    }

    /// The card: the way in and Start or Stop as its options, over what the
    /// feed heard. Read each frame, it drains the feed as it builds.
    ///
    /// - `self`: the card.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card's view.
    pub fn card(self: *Self, theme: ziggui.Theme) ziggui.View {
        const running = self.input.running();
        const options = gallery.Card.options(.{
            ziggui.Picker(self.mode.binding(), &mode_titles).pickerStyle(.segmented).disabled(running).help("Read the feed as each frame builds, or hand it to a tap on the audio thread"),
            if (running)
                ziggui.Button("Stop", ziggui.Callback.init(Self, self, Self.stop)).help("Close the microphone")
            else
                ziggui.Button("Start", ziggui.Callback.init(Self, self, Self.start)).help("Open the microphone; macOS asks for access the first time"),
        });
        const content = if (!running)
            ziggui.Text(self.describeStopped()).foregroundStyle(ziggui.BuildScope.shared().tokens().secondary_label).frameMaxWidth().frameAlign(.leading)
        else if (self.mode.get() == 0)
            self.readLine()
        else
            ziggui.TimelineView(.{ .periodic = .{ .by_ms = tap_refresh_ms } }, Self, self, Self.tapLine);
        return gallery.Card.viewWith(theme, "AudioInput: a live microphone feed for talk-back and calls, read each frame or tapped on the audio thread", names, options, gallery.Card.sample(theme, names, content));
    }

    /// Opens the microphone the way the picker says.
    ///
    /// - `self`: the card.
    fn start(self: *Self) void {
        self.read_count = 0;
        self.read_peak = 0;
        self.tapped_count.store(0, .monotonic);
        self.tapped_peak.store(0, .monotonic);
        _ = if (self.mode.get() == 0) self.input.start() else self.input.installTap(.{ .context = self, .function = Self.heard });
    }

    /// Closes the microphone.
    ///
    /// - `self`: the card.
    fn stop(self: *Self) void {
        self.input.stop();
    }

    /// Takes what the feed holds and describes it: read as the card builds,
    /// so a section not shown reads nothing and the feed keeps only its
    /// newest audio.
    ///
    /// - `self`: the card.
    /// - Returns: the line and the level.
    fn readLine(self: *Self) ziggui.View {
        var block: [1024]i16 = undefined;
        var peak: u32 = 0;
        while (true) {
            const count = self.input.read(&block);
            for (block[0..count]) |sample| peak = @max(peak, @abs(sample));
            self.read_count += count;
            if (count < block.len) break;
        }
        self.read_peak = peak;
        return Self.levelView(self.read_count, peak, "read each frame");
    }

    /// The tapped feed's line, redrawn every `tap_refresh_ms`: what the tap
    /// was handed, and the loudest since the last line.
    ///
    /// - `self`: the card.
    /// - `timeline`: the entry (unused: the counts are the tap's).
    /// - Returns: the line and the level.
    fn tapLine(self: *Self, timeline: ziggui.TimelineContext) ziggui.View {
        _ = timeline;
        const peak = self.tapped_peak.swap(0, .monotonic);
        return Self.levelView(self.tapped_count.load(.monotonic), peak, "tapped on the audio thread");
    }

    /// Counts and measures a block on the audio thread.
    ///
    /// - `context`: the card.
    /// - `samples`: what the microphone heard.
    fn heard(context: *anyopaque, samples: []const i16) void {
        const self: *Self = @ptrCast(@alignCast(context));
        var peak: u32 = 0;
        for (samples) |sample| peak = @max(peak, @abs(sample));
        _ = self.tapped_count.fetchAdd(samples.len, .monotonic);
        _ = self.tapped_peak.fetchMax(peak, .monotonic);
    }

    /// How much was heard and how loud.
    ///
    /// - `count`: samples heard since Start.
    /// - `peak`: the loudest of the latest, 0 to 32767.
    /// - `way`: how they came, for the line.
    /// - Returns: the line over a level bar.
    fn levelView(count: u64, peak: u32, way: []const u8) ziggui.View {
        const seconds = @as(f64, @floatFromInt(count)) / sample_rate;
        const words = ziggui.BuildScope.shared().print("{d:.1} s heard at {d} kHz, {s}", .{ seconds, sample_rate / 1000, way });
        return ziggui.VStack(.{
            ziggui.Text(words).monospaced().frameMaxWidth().frameAlign(.leading),
            ziggui.ProgressView(@as(f32, @floatFromInt(peak)) / std.math.maxInt(i16)),
        }).spacing(8);
    }

    /// Why nothing is heard while stopped.
    ///
    /// - `self`: the card.
    /// - Returns: the line.
    fn describeStopped(self: *const Self) []const u8 {
        if (ziggui.AudioDevices.backend() == null) return "No audio here (headless): the window's runtime installs the microphone.";
        if (self.input.failed) return "The microphone would not open: none is connected, or access was refused.";
        return "Start opens the microphone at 16 kHz; Tap hands its samples to the app on the audio thread, costing the window no frames.";
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "microphone card: read each frame or tapped, it counts what the fake microphone hears" {
    ziggui.TestAudioDevices.install();
    defer ziggui.TestAudioDevices.uninstall();
    var demo = MicrophoneDemo.init(std.testing.allocator);
    defer demo.deinit();

    demo.start();
    try std.testing.expect(demo.input.running());
    ziggui.TestAudioDevices.capture(&.{ 100, -2000, 300 });
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    ziggui.BuildScope.shared().begin(arena.allocator());
    defer ziggui.BuildScope.shared().end();
    _ = demo.readLine();
    try std.testing.expectEqual(@as(u64, 3), demo.read_count);
    try std.testing.expectEqual(@as(u32, 2000), demo.read_peak);
    demo.stop();

    demo.mode.set(1);
    demo.start();
    ziggui.TestAudioDevices.capture(&.{ 5, -7 });
    try std.testing.expectEqual(@as(u64, 2), demo.tapped_count.load(.monotonic));
    try std.testing.expectEqual(@as(u32, 7), demo.tapped_peak.load(.monotonic));
}
