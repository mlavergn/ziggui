//! A live microphone feed: mono 16-bit samples at the rate asked for,
//! handed to the app as they arrive, for sending on — talk-back to a
//! camera, a call — rather than kept as a take (`AudioRecorder`). Through the
//! installed `AudioDeviceBackend` (SDL's, which resamples to the rate asked
//! for). Two ways in: a tap the audio thread calls as it hears them
//! (`installTap`, after AVAudioNode's), which costs the UI nothing, or a
//! backlog the app reads once a frame (`start`, `read`), which asks for a
//! frame every `refresh_interval_ms` while it runs.

const std = @import("std");
const log = std.log.scoped(.ziggui_audio_input);
const mod = @import("module.zig");
const views = @import("../module.zig");
const events = @import("events");

/// A microphone feed the app owns, at a stable address while it runs (the
/// audio thread writes into it). Call it from the UI thread.
pub const AudioInput = struct {
    const Self = @This();

    /// How often a feed read by `read` asks for a frame, in milliseconds:
    /// the app reads at least this often.
    pub const refresh_interval_ms: u64 = 20;
    /// The most audio `read` holds for the app, in milliseconds: older
    /// samples are dropped as new ones come, so a reader that stops (a
    /// window hidden while the app reads as it builds) resumes on what the
    /// microphone hears now, never on a backlog, and memory stays bounded.
    pub const max_backlog_ms: u64 = 250;
    /// The most samples the backlog holds at any rate.
    pub const backlog_capacity = 16384;

    /// Samples per second, which the device's audio is converted to; set
    /// before `start` or `installTap`.
    sample_rate: u32,
    /// The device to capture from, or null for the system default.
    device: ?u32 = null,
    /// The open stream, while running.
    stream: ?*anyopaque = null,
    /// The backend the stream was opened with.
    backend: ?*const mod.AudioDeviceBackend = null,
    /// The last `start` or `installTap` could not open a device.
    failed: bool = false,
    /// The app's tap while one is installed; null while `read` takes the samples.
    tap: ?mod.AudioInputTap = null,

    // The backlog `read` takes from, which the audio thread fills.
    /// Guards the backlog's fields.
    backlog_lock: events.SpinLock = .{},
    /// Samples heard and not read, a ring.
    backlog: [backlog_capacity]i16 = undefined,
    /// Where the oldest waiting sample is in `backlog`.
    backlog_start: usize = 0,
    /// How many samples wait.
    backlog_length: usize = 0,
    /// The most that may wait: `max_backlog_ms` at the rate the feed opened with.
    backlog_limit: usize = 1,

    /// Makes a feed at `sample_rate`; nothing opens until `start` or `installTap`.
    ///
    /// - `sample_rate`: samples per second (8000 for telephone audio).
    /// - Returns: the feed.
    pub fn init(sample_rate: u32) Self {
        const self = Self{ .sample_rate = sample_rate };
        return self;
    }

    /// Closes the device.
    ///
    /// - `self`: the feed.
    pub fn deinit(self: *Self) void {
        self.stop();
    }

    /// Opens the microphone and keeps what it hears for `read`, asking for
    /// frames while it runs; the platform may ask the user's permission
    /// first (macOS: `NSMicrophoneUsageDescription`). A feed running with a
    /// tap is opened again without it.
    ///
    /// - `self`: the feed.
    /// - Returns: true when it runs; false when nothing can capture (no
    ///   backend, or the device would not open: `failed`).
    pub fn start(self: *Self) bool {
        if (self.stream != null and self.tap == null) return true;
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        self.stop();
        self.backlog_limit = Self.limitFor(self.sample_rate);
        self.backlog_start = 0;
        self.backlog_length = 0;
        if (!self.open(.{ .context = self, .function = Self.heard })) return false;
        Self.askForFrame();
        return true;
    }

    /// Opens the microphone and hands what it hears to `tap` on the audio
    /// thread as it arrives, as AVAudioNode's `installTap` does: nothing is
    /// kept, no frame is asked for, and `read` returns 0. A feed running
    /// otherwise is opened again with it.
    ///
    /// - `self`: the feed.
    /// - `tap`: where the samples go; never called again once `stop` returns.
    /// - Returns: true when it runs; false when nothing can capture (`failed`).
    pub fn installTap(self: *Self, tap: mod.AudioInputTap) bool {
        if (self.stream != null) if (self.tap) |installed| if (installed.sameAs(tap)) return true;
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        self.stop();
        if (!self.open(tap)) return false;
        self.tap = tap;
        return true;
    }

    /// Stops capturing and closes the device; what it held is dropped, and
    /// a tap is never called again.
    ///
    /// - `self`: the feed.
    pub fn stop(self: *Self) void {
        const stream = self.stream orelse return;
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        self.backend.?.close(stream);
        self.stream = null;
        self.backend = null;
        self.tap = null;
    }

    /// Whether it is capturing.
    ///
    /// - `self`: the feed.
    /// - Returns: true between `start` or `installTap` and `stop`.
    pub fn running(self: *const Self) bool {
        return self.stream != null;
    }

    /// Takes captured samples, oldest first, and while running asks for the
    /// next frame; call it each frame until it returns less than it was given.
    ///
    /// - `self`: the feed.
    /// - `samples`: room for them.
    /// - Returns: how many it filled; 0 when none wait, or it is stopped or tapped.
    pub fn read(self: *Self, samples: []i16) usize {
        if (self.stream == null or self.tap != null) return 0;
        Self.askForFrame();
        self.backlog_lock.acquire();
        defer self.backlog_lock.release();
        const count = @min(samples.len, self.backlog_length);
        for (samples[0..count], 0..) |*sample, index| sample.* = self.backlog[(self.backlog_start + index) % backlog_capacity];
        self.backlog_start = (self.backlog_start + count) % backlog_capacity;
        self.backlog_length -= count;
        return count;
    }

    /// Opens a stream through the installed backend that hands its samples to `tap`.
    ///
    /// - `self`: the feed.
    /// - `tap`: where the samples go.
    /// - Returns: true when it opened; false, setting `failed`, when not.
    fn open(self: *Self, tap: mod.AudioInputTap) bool {
        const installed = mod.AudioDevices.backend() orelse {
            self.failed = true;
            return false;
        };
        const opened = installed.open_tap(self.device, self.sample_rate, tap) orelse {
            self.failed = true;
            return false;
        };
        self.stream = opened;
        self.backend = installed;
        self.failed = false;
        return true;
    }

    /// Keeps samples the audio thread heard for `read`, dropping the oldest
    /// past `backlog_limit`.
    ///
    /// - `context`: the feed.
    /// - `samples`: what the microphone heard.
    fn heard(context: *anyopaque, samples: []const i16) void {
        const self: *Self = @ptrCast(@alignCast(context));
        self.backlog_lock.acquire();
        defer self.backlog_lock.release();
        const limit = self.backlog_limit;
        // More than fits: only the newest are worth keeping.
        const kept = samples[samples.len -| limit..];
        const overflow = (self.backlog_length + kept.len) -| limit;
        self.backlog_start = (self.backlog_start + overflow) % backlog_capacity;
        self.backlog_length -= overflow;
        for (kept) |sample| {
            self.backlog[(self.backlog_start + self.backlog_length) % backlog_capacity] = sample;
            self.backlog_length += 1;
        }
    }

    /// The most samples the backlog keeps at a rate.
    ///
    /// - `sample_rate`: samples per second.
    /// - Returns: `max_backlog_ms` of them, between 1 and `backlog_capacity`.
    fn limitFor(sample_rate: u32) usize {
        const wanted = @as(u64, sample_rate) * max_backlog_ms / std.time.ms_per_s;
        return @intCast(std.math.clamp(wanted, 1, backlog_capacity));
    }

    /// Asks the frame clock for a frame `refresh_interval_ms` from now.
    fn askForFrame() void {
        const clock = views.FrameClock.shared();
        clock.requestFrameAt(clock.time() + Self.refresh_interval_ms);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "audio input: hands over what the microphone hears, at its rate, until stopped" {
    mod.TestAudioDevices.install();
    defer mod.TestAudioDevices.uninstall();
    var input = AudioInput.init(8000);
    defer input.deinit();
    try std.testing.expect(input.start());
    const stream = mod.TestAudioDevices.stream(.recording);
    try std.testing.expect(stream.open);
    try std.testing.expectEqual(@as(u32, 8000), stream.sample_rate);

    mod.TestAudioDevices.capture(&.{ 1, 2, 3 });
    var buffer: [2]i16 = undefined;
    try std.testing.expectEqual(@as(usize, 2), input.read(&buffer));
    try std.testing.expectEqualSlices(i16, &.{ 1, 2 }, &buffer);
    try std.testing.expectEqual(@as(usize, 1), input.read(&buffer));
    try std.testing.expectEqual(@as(i16, 3), buffer[0]);
    try std.testing.expectEqual(@as(usize, 0), input.read(&buffer));

    input.stop();
    try std.testing.expect(!stream.open and !input.running());
    try std.testing.expectEqual(@as(usize, 0), input.read(&buffer));
}

test "audio input: a reader that stops resumes on the newest audio, the backlog bounded" {
    mod.TestAudioDevices.install();
    defer mod.TestAudioDevices.uninstall();
    // 250 ms at 8 kHz: 2000 samples kept.
    var input = AudioInput.init(8000);
    defer input.deinit();
    try std.testing.expect(input.start());
    var heard: [1500]i16 = undefined;
    for (0..4) |block| {
        for (&heard, 0..) |*sample, index| sample.* = @intCast(block * heard.len + index);
        mod.TestAudioDevices.capture(&heard);
    }
    var buffer: [4096]i16 = undefined;
    const count = input.read(&buffer);
    try std.testing.expectEqual(@as(usize, 2000), count);
    // The last 2000 of the 6000 heard, in order.
    try std.testing.expectEqual(@as(i16, 4000), buffer[0]);
    try std.testing.expectEqual(@as(i16, 5999), buffer[count - 1]);
    try std.testing.expectEqual(@as(usize, 0), input.read(&buffer));
}

test "audio input: a tap hears the microphone at once and read takes nothing" {
    const Sink = struct {
        const Self = @This();

        /// What the tap heard.
        heard: [8]i16 = undefined,
        /// How many of `heard` are used.
        length: usize = 0,

        /// Keeps a block.
        ///
        /// - `context`: the sink.
        /// - `samples`: the block.
        fn take(context: *anyopaque, samples: []const i16) void {
            const sink: *Self = @ptrCast(@alignCast(context));
            @memcpy(sink.heard[sink.length..][0..samples.len], samples);
            sink.length += samples.len;
        }
    };
    mod.TestAudioDevices.install();
    defer mod.TestAudioDevices.uninstall();
    var sink = Sink{};
    var input = AudioInput.init(16_000);
    defer input.deinit();
    try std.testing.expect(input.installTap(.{ .context = &sink, .function = Sink.take }));
    mod.TestAudioDevices.capture(&.{ 4, 5, 6 });
    try std.testing.expectEqualSlices(i16, &.{ 4, 5, 6 }, sink.heard[0..sink.length]);
    var buffer: [4]i16 = undefined;
    try std.testing.expectEqual(@as(usize, 0), input.read(&buffer));

    // Back to reading: the tap hears no more.
    try std.testing.expect(input.start());
    mod.TestAudioDevices.capture(&.{7});
    try std.testing.expectEqual(@as(usize, 3), sink.length);
    try std.testing.expectEqual(@as(usize, 1), input.read(&buffer));

    input.stop();
    try std.testing.expect(!mod.TestAudioDevices.stream(.recording).open);
}

test "audio input: fails without a device" {
    mod.TestAudioDevices.install();
    defer mod.TestAudioDevices.uninstall();
    mod.TestAudioDevices.refuse_open = true;
    defer mod.TestAudioDevices.refuse_open = false;
    var input = AudioInput.init(8000);
    defer input.deinit();
    try std.testing.expect(!input.start());
    try std.testing.expect(input.failed);
    try std.testing.expect(!input.installTap(.{ .context = &input, .function = AudioInput.heard }));
}
