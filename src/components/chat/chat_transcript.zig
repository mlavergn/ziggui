//! A chat transcript: messages as bubbles, the person's at the trailing edge
//! and the assistant's at the leading edge, code and quotes inside them, an
//! app's notes as centred captions; it scrolls itself, keeps the newest
//! message in sight unless the reader has scrolled up, and builds only the
//! messages in view, measuring those near it.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_chat_transcript);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");

/// Where a transcript's reader is: the message at the top of the viewport,
/// by its index and key, and how far into it the viewport starts.
const TranscriptAnchor = struct {
    const Self = @This();

    /// The message's index.
    index: usize,

    /// Its key (`ChatMeasure.key`).
    key: u64,

    /// The viewport's top less the message's, in points.
    within: f32,
};

/// What the transcript's `GeometryReader` builds from, in the build arena.
const Transcript = struct {
    const Self = @This();

    /// The room above the first message and below the last, in points.
    const padding: f32 = 12;

    /// The room at either side of a message, in points.
    const inset: f32 = 12;

    /// The room between two messages, in points.
    const spacing: f32 = 10;

    /// The room between a message's blocks, in points.
    const block_spacing: f32 = 6;

    /// The widest a bubble grows, as a share of the transcript's width.
    const bubble_share: f32 = 0.75;

    /// A busy mark's side, in points.
    const mark_side: f32 = 8;

    /// The most passes a frame makes measuring what comes near the viewport,
    /// as each pass's heights move the viewport over other messages.
    const measure_passes: usize = 4;

    /// A new message's height before any message is measured, in points.
    const default_estimate: f32 = 40;

    /// The transcript's state; app-owned.
    state: *mod.ChatTranscriptState,

    /// The messages, the app's.
    messages: []const mod.ChatMessage,

    /// What it shows besides them.
    options: mod.ChatTranscriptOptions,

    /// The transcript at its size: keeps each message's key and height
    /// (estimated where unmeasured), measures what is new, changed or at a
    /// new width near the viewport, keeps the newest message in sight or the
    /// reader's place (the message at the viewport's top, found by its key,
    /// so messages coming or going above it move nothing), and builds the
    /// messages in view (and one either side) between spaces standing for
    /// the rest, in a scroll view over the state's scroll position.
    ///
    /// - `self`: the transcript.
    /// - `size`: the room it has.
    /// - Returns: the content.
    fn build(self: *const Self, size: renderer.Size) views.View {
        const state = self.state;
        // The reader scrolled up since the last frame: stop following until
        // they come back to the end.
        if (state.scroll.content_height > 0) state.following = state.scroll.atBottom();
        const anchor = if (state.following) null else self.anchorAt(state.scroll.offset);
        if (state.width != size.width) {
            for (state.measures.items) |*measure| measure.exact = false;
            state.width = size.width;
        }
        const estimate = self.estimatedHeight();
        const measured_before = state.measures.items.len;
        state.measures.resize(state.allocator, self.messages.len) catch |err| {
            log.warn("the transcript's measures could not grow: {s}", .{@errorName(err)});
            return views.Empty();
        };
        if (self.messages.len > measured_before) @memset(state.measures.items[measured_before..], .{ .height = estimate });
        const newest_assistant = self.newestAssistant();
        for (self.messages, state.measures.items, 0..) |*message, *measure, index| {
            const key = self.keyOf(message, index == newest_assistant);
            if (measure.key != key) measure.* = .{ .key = key, .height = measure.height };
        }
        const place = if (anchor) |held| self.findAnchor(held) else null;
        var offset = state.scroll.offset;
        for (0..Self.measure_passes) |_| {
            offset = self.offsetFor(place, size.height);
            if (!self.measureNear(offset, size.height, newest_assistant, size.width)) break;
        }
        offset = self.offsetFor(place, size.height);
        state.scroll.offset = offset;
        state.built = self.inView(offset, size.height);
        return views.ScrollViewState(&state.scroll, self.stack(state.built, self.contentHeight(), newest_assistant, size.width));
    }

    /// A message's key: what it holds and whether it bears the busy mark,
    /// which changes its height.
    ///
    /// - `self`: the transcript.
    /// - `message`: the message.
    /// - `newest_assistant`: whether it is the newest assistant message.
    /// - Returns: the key.
    fn keyOf(self: *const Self, message: *const mod.ChatMessage, newest_assistant: bool) u64 {
        const key = message.contentKey();
        if (!(newest_assistant and self.options.busy)) return key;
        return std.hash.Wyhash.hash(1, std.mem.asBytes(&key));
    }

    /// What a message not yet measured is taken to be: the measured messages'
    /// average height, else `default_estimate`.
    ///
    /// - `self`: the transcript.
    /// - Returns: the height, in points.
    fn estimatedHeight(self: *const Self) f32 {
        var total: f32 = 0;
        var count: usize = 0;
        for (self.state.measures.items) |measure| {
            if (!measure.exact) continue;
            total += measure.height;
            count += 1;
        }
        if (count == 0) return Self.default_estimate;
        return total / @as(f32, @floatFromInt(count));
    }

    /// The reader's place in the last frame's measures: the message whose
    /// stretch (with the spacing after it) holds the viewport's top.
    ///
    /// - `self`: the transcript.
    /// - `offset`: the scroll offset.
    /// - Returns: the anchor, or null with no messages.
    fn anchorAt(self: *const Self, offset: f32) ?TranscriptAnchor {
        const measures = self.state.measures.items;
        if (measures.len == 0) return null;
        var top: f32 = Self.padding;
        for (measures, 0..) |measure, index| {
            const next = top + measure.height + Self.spacing;
            if (next > offset or index + 1 == measures.len) return .{ .index = index, .key = measure.key, .within = offset - top };
            top = next;
        }
        unreachable;
    }

    /// Where the anchored message is now: the index nearest its old one whose
    /// message has its key, else its old index (the message changed), kept
    /// within the messages.
    ///
    /// - `self`: the transcript.
    /// - `anchor`: the reader's place in the last frame.
    /// - Returns: the place now, or null with no messages.
    fn findAnchor(self: *const Self, anchor: TranscriptAnchor) ?TranscriptAnchor {
        const measures = self.state.measures.items;
        if (measures.len == 0) return null;
        var distance: usize = 0;
        while (distance < measures.len) : (distance += 1) {
            if (anchor.index + distance < measures.len and measures[anchor.index + distance].key == anchor.key) return .{ .index = anchor.index + distance, .key = anchor.key, .within = anchor.within };
            if (distance <= anchor.index and anchor.index - distance < measures.len and measures[anchor.index - distance].key == anchor.key) return .{ .index = anchor.index - distance, .key = anchor.key, .within = anchor.within };
        }
        return .{ .index = @min(anchor.index, measures.len - 1), .key = anchor.key, .within = anchor.within };
    }

    /// The scroll offset for the heights as they stand: the end while
    /// following, else the anchored message's top plus how far into it the
    /// reader was, within the content.
    ///
    /// - `self`: the transcript.
    /// - `place`: the anchored message, or null to keep the offset.
    /// - `viewport`: the viewport's height.
    /// - Returns: the offset.
    fn offsetFor(self: *const Self, place: ?TranscriptAnchor, viewport: f32) f32 {
        const bottom = @max(0, self.contentHeight() - viewport);
        if (self.state.following) return bottom;
        const held = place orelse return @min(self.state.scroll.offset, bottom);
        return std.math.clamp(self.topOf(held.index) + held.within, 0, bottom);
    }

    /// Measures each message not measured at this width and key within a
    /// viewport of the viewport, either side; one that cannot be measured
    /// keeps its estimate and is tried again next time.
    ///
    /// - `self`: the transcript.
    /// - `offset`: the scroll offset.
    /// - `viewport`: the viewport's height.
    /// - `newest_assistant`: the index of the newest assistant message, or the count for none.
    /// - `width`: the transcript's width.
    /// - Returns: whether any height changed.
    fn measureNear(self: *const Self, offset: f32, viewport: f32, newest_assistant: usize, width: f32) bool {
        const scope = views.BuildScope.shared();
        var changed = false;
        var top: f32 = Self.padding;
        for (self.messages, self.state.measures.items, 0..) |*message, *measure, index| {
            const bottom = top + measure.height;
            if (top > offset + 2 * viewport) break;
            if (!measure.exact and bottom >= offset - viewport) {
                const row = self.messageRow(message, index == newest_assistant, width);
                if (scope.measure(row, .{ .width = width, .height = null })) |measured| {
                    if (measured.height != measure.height) changed = true;
                    measure.height = measured.height;
                    measure.exact = true;
                }
            }
            top += measure.height + Self.spacing;
        }
        return changed;
    }

    /// A message's top in the content, from the heights as they stand.
    ///
    /// - `self`: the transcript.
    /// - `index`: the message's index.
    /// - Returns: its top, in points.
    fn topOf(self: *const Self, index: usize) f32 {
        var top: f32 = Self.padding;
        for (self.state.measures.items[0..index]) |measure| top += measure.height + Self.spacing;
        return top;
    }

    /// Every message's height together, spaced and padded.
    ///
    /// - `self`: the transcript.
    /// - Returns: the content's height, in points.
    fn contentHeight(self: *const Self) f32 {
        const count = self.state.measures.items.len;
        if (count == 0) return 2 * Self.padding;
        return self.topOf(count) - Self.spacing + Self.padding;
    }

    /// The messages overlapping the viewport, and one either side.
    ///
    /// - `self`: the transcript.
    /// - `offset`: the scroll offset.
    /// - `viewport`: the viewport's height.
    /// - Returns: the range to build.
    fn inView(self: *const Self, offset: f32, viewport: f32) views.RowRange {
        var start: usize = self.messages.len;
        var end: usize = 0;
        var top: f32 = Self.padding;
        for (self.state.measures.items, 0..) |measure, index| {
            const bottom = top + measure.height;
            if (bottom >= offset and top <= offset + viewport) {
                start = @min(start, index);
                end = index + 1;
            }
            top = bottom + Self.spacing;
        }
        if (start >= end) return .{ .start = 0, .end = 0 };
        return .{ .start = start -| 1, .end = @min(self.messages.len, end + 1) };
    }

    /// The scroll view's content: a space as tall as the messages above the
    /// range, the range's rows, and a space for those below.
    ///
    /// - `self`: the transcript.
    /// - `range`: the messages to build.
    /// - `content_height`: every message's height together, padded.
    /// - `newest_assistant`: the index of the newest assistant message, or the count for none.
    /// - `width`: the transcript's width.
    /// - Returns: the stack.
    fn stack(self: *const Self, range: views.RowRange, content_height: f32, newest_assistant: usize, width: f32) views.View {
        const allocator = views.BuildScope.shared().allocator();
        var above: f32 = Self.padding;
        for (self.state.measures.items[0..range.start]) |measure| above += measure.height + Self.spacing;
        var built_height: f32 = 0;
        for (self.state.measures.items[range.start..range.end]) |measure| built_height += measure.height + Self.spacing;
        const below = @max(0, content_height - above - built_height + (if (range.end > range.start) Self.spacing else 0));
        const rows = allocator.alloc(views.View, range.end - range.start + 2) catch @panic("oom");
        rows[0] = Self.space(above);
        for (self.messages[range.start..range.end], rows[1 .. rows.len - 1], range.start..) |*message, *row, index| {
            row.* = self.messageRow(message, index == newest_assistant, width);
        }
        rows[rows.len - 1] = Self.space(below);
        // The spaces stand in for the spacing either side of the built rows.
        return views.StackBuilder.fromSlice(.vertical, 0, .leading, Self.spaced(rows)).frameMaxWidth();
    }

    /// The rows with a message's spacing after each built row but the last.
    ///
    /// - `rows`: the spaces and the built rows.
    /// - Returns: the rows, spaced, in the build arena.
    fn spaced(rows: []views.View) []const views.View {
        if (rows.len <= 3) return rows;
        const allocator = views.BuildScope.shared().allocator();
        const out = allocator.alloc(views.View, rows.len + (rows.len - 3)) catch @panic("oom");
        var at: usize = 0;
        for (rows, 0..) |row, index| {
            out[at] = row;
            at += 1;
            if (index >= 1 and index + 2 < rows.len) {
                out[at] = Self.space(Self.spacing);
                at += 1;
            }
        }
        return out[0..at];
    }

    /// An empty space of a height, standing for messages not built.
    ///
    /// - `height`: its height, in points.
    /// - Returns: the space.
    fn space(height: f32) views.View {
        return views.Rectangle(renderer.Color.transparent).frameHeight(height).frameMaxWidth();
    }

    /// The index of the newest assistant message, where a busy mark goes.
    ///
    /// - `self`: the transcript.
    /// - Returns: its index, or the count when there is none.
    fn newestAssistant(self: *const Self) usize {
        var index = self.messages.len;
        while (index > 0) {
            index -= 1;
            if (self.messages[index].role == .assistant) return index;
        }
        return self.messages.len;
    }

    /// One message's row, as wide as the transcript: a bubble at its side,
    /// or a centred caption for an app's note.
    ///
    /// - `self`: the transcript.
    /// - `message`: the message.
    /// - `newest_assistant`: whether it is the newest assistant message.
    /// - `width`: the transcript's width.
    /// - Returns: the row.
    fn messageRow(self: *const Self, message: *const mod.ChatMessage, newest_assistant: bool, width: f32) views.View {
        const tokens = views.BuildScope.shared().tokens();
        const cap = @max(0, (width - 2 * Self.inset) * Self.bubble_share);
        const blocks = Self.blocksView(message.blocks);
        const content = switch (message.role) {
            .user => views.HStack(.{
                views.Spacer(),
                views.HStack(.{views.Bubble(blocks, tokens.accent_soft)}).frameCap(cap),
            }),
            .assistant => views.HStack(.{
                if (newest_assistant and self.options.busy) views.StatusMark(.busy, Self.mark_side) else views.Empty(),
                views.HStack(.{views.Bubble(blocks, tokens.quaternary_fill)}).frameCap(cap),
                views.Spacer(),
            }).spacing(6),
            .system => views.HStack(.{
                views.Spacer(),
                blocks.font(.caption).foregroundStyle(tokens.secondary_label),
                views.Spacer(),
            }),
        };
        return content.paddingInsets(.{ .leading = Self.inset, .trailing = Self.inset }).frameMaxWidth();
    }

    /// A message's blocks, top to bottom.
    ///
    /// - `blocks`: the blocks.
    /// - Returns: the stack.
    fn blocksView(blocks: []const mod.ChatBlock) views.View {
        const allocator = views.BuildScope.shared().allocator();
        const block_views = allocator.alloc(views.View, blocks.len) catch @panic("oom");
        for (blocks, block_views) |block, *view| view.* = switch (block) {
            .text => |text| views.WrappedText(text).textSelection(.enabled),
            .code => |code| views.CodeBlock(code),
            .quote => |quote| views.Quote(views.WrappedText(quote).textSelection(.enabled)),
        };
        return views.StackBuilder.fromSlice(.vertical, Self.block_spacing, .leading, block_views);
    }
};

/// A chat transcript over app-owned `messages` and `state`: the person's
/// messages as bubbles at the trailing edge on the accent tint, the
/// assistant's at the leading edge on the control fill, each at most three
/// quarters of the width, an app's notes as centred captions; prose wrapped
/// and selectable, code in a `CodeBlock`, quotes behind a `Quote`'s bar; with
/// `options.busy`, a busy `StatusMark` beside the newest assistant message.
/// It fills the room it is given and scrolls itself, keeping the newest
/// message in sight as messages arrive or grow until the reader scrolls up,
/// and again once they scroll back to the end, and otherwise holding the
/// reader's place as messages above it come, go or change. A message is
/// measured at the transcript's width as it comes near the viewport (again
/// when the width or the message changes; its key, `ChatMessage.contentKey`,
/// says so), the rest standing at their last or an estimated height, and only
/// the messages in view, and one either side, are built.
///
/// Messages are drawn as given: text from someone else (a model's reply, a
/// peer's message) goes through `views.DisplayText.clean` first, so invalid
/// UTF-8 and invisible reordering characters cannot disguise what it says.
///
/// - `state`: the scroll position and the measures; app-owned, at a stable address.
/// - `messages`: the messages, oldest first; the app's, kept until the frame renders.
/// - `options`: what it shows besides them.
/// - Returns: the transcript.
pub fn ChatTranscript(state: *mod.ChatTranscriptState, messages: []const mod.ChatMessage, options: mod.ChatTranscriptOptions) views.View {
    const transcript = views.BuildScope.shared().allocator().create(Transcript) catch @panic("oom");
    transcript.* = .{ .state = state, .messages = messages, .options = options };
    return views.GeometryReader(Transcript, transcript, Transcript.build);
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// Messages for the tests below.
const TestSupport = struct {
    const Self = @This();

    /// A short block.
    const hello = [_]mod.ChatBlock{.{ .text = "Hello" }};

    /// A long block, wrapping at a narrow width.
    const long = [_]mod.ChatBlock{.{ .text = "A reply long enough to wrap onto several lines once the transcript is narrow, so its height depends on the width." }};

    /// Draws a transcript.
    ///
    /// - `window`: the test window.
    /// - `state`: the transcript's state.
    /// - `messages`: the messages.
    /// - `options`: what it shows besides them.
    /// - `width`: the window's width.
    /// - `height`: the window's height.
    /// - Returns: the frame, which the caller frees; propagates allocation failure.
    fn draw(window: *views.TestWindow, state: *mod.ChatTranscriptState, messages: []const mod.ChatMessage, options: mod.ChatTranscriptOptions, width: u32, height: u32) !renderer.Framebuffer {
        window.begin(renderer.MacosTheme.light);
        const view = ChatTranscript(state, messages, options);
        window.end();
        return window.render(view, width, height);
    }

    /// The leftmost pixel in a row of the frame that is not the white ground.
    ///
    /// - `frame`: the frame.
    /// - `y`: the row.
    /// - Returns: its x, or the frame's width when the row is all ground.
    fn firstInk(frame: *const renderer.Framebuffer, y: u32) u32 {
        var x: u32 = 0;
        while (x < frame.width) : (x += 1) {
            const pixel = frame.at(x, y);
            if (pixel.r < 0.97 or pixel.g < 0.97 or pixel.b < 0.97) return x;
        }
        return frame.width;
    }
};

test "the person's bubbles sit at the trailing side, the assistant's at the leading side" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = mod.ChatTranscriptState.init(std.testing.allocator);
    defer state.deinit();
    const messages = [_]mod.ChatMessage{
        .{ .role = .user, .blocks = &TestSupport.hello },
        .{ .role = .assistant, .blocks = &TestSupport.hello },
    };
    var frame = try TestSupport.draw(window, &state, &messages, .{}, 400, 300);
    defer frame.deinit();
    const first_middle: u32 = @intFromFloat(Transcript.padding + state.measures.items[0].height / 2);
    const second_middle: u32 = @intFromFloat(Transcript.padding + state.measures.items[0].height + Transcript.spacing + state.measures.items[1].height / 2);
    try std.testing.expect(TestSupport.firstInk(&frame, first_middle) > 200);
    try std.testing.expect(TestSupport.firstInk(&frame, second_middle) < 40);
}

test "a busy transcript marks the newest assistant message" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = mod.ChatTranscriptState.init(std.testing.allocator);
    defer state.deinit();
    const messages = [_]mod.ChatMessage{.{ .role = .assistant, .blocks = &TestSupport.hello }};
    var idle = try TestSupport.draw(window, &state, &messages, .{}, 400, 120);
    defer idle.deinit();
    var busy = try TestSupport.draw(window, &state, &messages, .{ .busy = true }, 400, 120);
    defer busy.deinit();
    const middle: u32 = @intFromFloat(Transcript.padding + state.measures.items[0].height / 2);
    // The mark comes first, the bubble after it.
    const mark_x: u32 = @intFromFloat(Transcript.inset + Transcript.mark_side / 2);
    const tokens = views.BuildScope.shared().tokens();
    try std.testing.expect(busy.at(mark_x, middle).approxEql(tokens.accent, 0.1));
    try std.testing.expect(!idle.at(mark_x, middle).approxEql(tokens.accent, 0.1));
}

test "the transcript follows the newest message until the reader scrolls up, and again at the end" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = mod.ChatTranscriptState.init(std.testing.allocator);
    defer state.deinit();
    var messages: [40]mod.ChatMessage = undefined;
    for (&messages) |*message| message.* = .{ .role = .assistant, .blocks = &TestSupport.hello };
    var first = try TestSupport.draw(window, &state, messages[0..30], .{}, 400, 300);
    first.deinit();
    try std.testing.expect(state.scroll.atBottom() and state.scroll.offset > 0);
    // The reader scrolls up: a new message leaves them where they are.
    state.scroll.offset = 0;
    var second = try TestSupport.draw(window, &state, messages[0..31], .{}, 400, 300);
    second.deinit();
    try std.testing.expect(!state.following);
    try std.testing.expectEqual(@as(f32, 0), state.scroll.offset);
    // Back at the end, it follows again.
    state.scroll.offset = state.scroll.maxOffset();
    var third = try TestSupport.draw(window, &state, messages[0..31], .{}, 400, 300);
    third.deinit();
    var fourth = try TestSupport.draw(window, &state, messages[0..40], .{}, 400, 300);
    fourth.deinit();
    try std.testing.expect(state.following and state.scroll.atBottom());
}

test "only the messages near the viewport are built and measured, and a width change measures them again" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = mod.ChatTranscriptState.init(std.testing.allocator);
    defer state.deinit();
    var messages: [200]mod.ChatMessage = undefined;
    for (&messages) |*message| message.* = .{ .role = .assistant, .blocks = &TestSupport.long };
    var wide = try TestSupport.draw(window, &state, &messages, .{}, 600, 300);
    wide.deinit();
    try std.testing.expect(state.built.end - state.built.start < 20);
    try std.testing.expectEqual(messages.len, state.built.end);
    try std.testing.expect(state.measures.items[messages.len - 1].exact);
    try std.testing.expect(!state.measures.items[0].exact);
    const wide_height = state.measures.items[messages.len - 1].height;
    var narrow = try TestSupport.draw(window, &state, &messages, .{}, 240, 300);
    narrow.deinit();
    try std.testing.expect(state.measures.items[messages.len - 1].exact);
    try std.testing.expect(state.measures.items[messages.len - 1].height > wide_height);
    try std.testing.expect(state.scroll.atBottom());
}

test "messages coming or changing above the viewport keep the reader's place" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = mod.ChatTranscriptState.init(std.testing.allocator);
    defer state.deinit();
    var messages: [33]mod.ChatMessage = undefined;
    const blocks = try std.testing.allocator.alloc([1]mod.ChatBlock, messages.len);
    defer std.testing.allocator.free(blocks);
    // Each message its own blocks, as an app's are, so each has its own key.
    for (&messages, blocks) |*message, *block| {
        block.* = TestSupport.hello;
        message.* = .{ .role = .assistant, .blocks = block };
    }
    var first = try TestSupport.draw(window, &state, messages[3..], .{}, 300, 200);
    first.deinit();
    // The reader stops in the middle.
    state.scroll.offset = state.scroll.maxOffset() / 2;
    var second = try TestSupport.draw(window, &state, messages[3..], .{}, 300, 200);
    second.deinit();
    const anchor = Transcript.anchorAt(&.{ .state = &state, .messages = messages[3..], .options = .{} }, state.scroll.offset).?;
    // Three messages arrive above everything.
    for (messages[0..3]) |*message| message.blocks = &TestSupport.long;
    var third = try TestSupport.draw(window, &state, &messages, .{}, 300, 200);
    third.deinit();
    const moved = Transcript.anchorAt(&.{ .state = &state, .messages = &messages, .options = .{} }, state.scroll.offset).?;
    try std.testing.expectEqual(anchor.index + 3, moved.index);
    try std.testing.expectApproxEqAbs(anchor.within, moved.within, 0.5);
    // The first message grows, far above: still where they were.
    messages[0].blocks = &TestSupport.hello;
    var fourth = try TestSupport.draw(window, &state, &messages, .{}, 300, 200);
    fourth.deinit();
    const held = Transcript.anchorAt(&.{ .state = &state, .messages = &messages, .options = .{} }, state.scroll.offset).?;
    try std.testing.expectEqual(moved.index, held.index);
    try std.testing.expectApproxEqAbs(moved.within, held.within, 0.5);
}

test "the busy mark is part of a message's key" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = mod.ChatTranscriptState.init(std.testing.allocator);
    defer state.deinit();
    const messages = [_]mod.ChatMessage{.{ .role = .assistant, .blocks = &TestSupport.hello }};
    var idle = try TestSupport.draw(window, &state, &messages, .{}, 400, 120);
    idle.deinit();
    const idle_key = state.measures.items[0].key;
    var busy = try TestSupport.draw(window, &state, &messages, .{ .busy = true }, 400, 120);
    busy.deinit();
    try std.testing.expect(state.measures.items[0].key != idle_key);
    try std.testing.expect(state.measures.items[0].exact);
}

test "a message that cannot be measured keeps its estimate and is measured on the next frame that can" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = mod.ChatTranscriptState.init(std.testing.allocator);
    defer state.deinit();
    const messages = [_]mod.ChatMessage{.{ .role = .assistant, .blocks = &TestSupport.long }};
    // Built outside a `GeometryReader`, nothing can be measured.
    window.begin(renderer.MacosTheme.light);
    const transcript: Transcript = .{ .state = &state, .messages = &messages, .options = .{} };
    _ = transcript.build(.{ .width = 240, .height = 300 });
    window.end();
    try std.testing.expect(!state.measures.items[0].exact);
    try std.testing.expectEqual(Transcript.default_estimate, state.measures.items[0].height);
    // Drawn as it should be, it is measured: the long reply wraps taller than the estimate.
    var frame = try TestSupport.draw(window, &state, &messages, .{}, 240, 300);
    frame.deinit();
    try std.testing.expect(state.measures.items[0].exact);
    try std.testing.expect(state.measures.items[0].height > Transcript.default_estimate);
}
