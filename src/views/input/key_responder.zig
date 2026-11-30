//! A view that takes the keyboard itself while it holds the focus (a terminal).

const std = @import("std");
const log = std.log.scoped(.ziggui_key_responder);

/// What takes the keys and typed text while it holds the keyboard focus in
/// place of a text field (`Focus.setResponder`): a view that reads keys
/// itself, such as `TerminalView`. The event loop offers it each key-down
/// after the app's key handler and before the text editing keys, and each
/// typed text (after IME composition) before any field; what it leaves goes
/// on as before. Its context is app-owned state at a stable address, which
/// `Focus.forgetResponder` drops as that state goes away.
pub const KeyResponder = struct {
    const Self = @This();

    /// The responder's state, handed back to its functions.
    context: *anyopaque,

    /// Takes a key-down.
    ///
    /// - `context`: the responder's state.
    /// - `keycode`: the SDL keycode (`SdlKey`).
    /// - `modifiers`: the modifier mask (`SdlKey.*_mask`).
    /// - Returns: true when it took the key.
    key_down: *const fn (context: *anyopaque, keycode: u32, modifiers: u16) bool,

    /// Takes typed text.
    ///
    /// - `context`: the responder's state.
    /// - `typed`: the UTF-8 text typed.
    /// - Returns: true when it took the text.
    text: *const fn (context: *anyopaque, typed: []const u8) bool,

    /// A responder over a method pair of `T`.
    ///
    /// - `T`: the responder's state type.
    /// - `context`: the state, at a stable address.
    /// - `key_down`: takes a key-down; true when taken.
    /// - `text`: takes typed text; true when taken.
    /// - Returns: the responder.
    pub fn init(comptime T: type, context: *T, comptime key_down: fn (*T, u32, u16) bool, comptime text: fn (*T, []const u8) bool) Self {
        const Trampoline = struct {
            const Self = @This();

            /// Calls `key_down` on the state.
            ///
            /// - `pointer`: the state.
            /// - `keycode`: the SDL keycode.
            /// - `modifiers`: the modifier mask.
            /// - Returns: what `key_down` returns.
            fn keyDown(pointer: *anyopaque, keycode: u32, modifiers: u16) bool {
                return key_down(@ptrCast(@alignCast(pointer)), keycode, modifiers);
            }

            /// Calls `text` on the state.
            ///
            /// - `pointer`: the state.
            /// - `typed`: the text.
            /// - Returns: what `text` returns.
            fn typedText(pointer: *anyopaque, typed: []const u8) bool {
                return text(@ptrCast(@alignCast(pointer)), typed);
            }
        };
        const self = Self{ .context = context, .key_down = Trampoline.keyDown, .text = Trampoline.typedText };
        return self;
    }

    /// Offers the responder a key-down.
    ///
    /// - `self`: the responder.
    /// - `keycode`: the SDL keycode.
    /// - `modifiers`: the modifier mask.
    /// - Returns: true when it took the key.
    pub fn keyDown(self: *const Self, keycode: u32, modifiers: u16) bool {
        return self.key_down(self.context, keycode, modifiers);
    }

    /// Offers the responder typed text.
    ///
    /// - `self`: the responder.
    /// - `typed`: the UTF-8 text.
    /// - Returns: true when it took the text.
    pub fn typeText(self: *const Self, typed: []const u8) bool {
        return self.text(self.context, typed);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a responder calls its state's methods" {
    const Probe = struct {
        const Self = @This();

        /// How many keys it was offered.
        keys: u32 = 0,
        /// How many bytes it was typed.
        typed: usize = 0,

        /// Counts the key and takes only `a`.
        ///
        /// - `self`: the probe.
        /// - `keycode`: the key's `SDL_Keycode`.
        /// - `modifiers`: its `SDL_Keymod` mask.
        /// - Returns: whether it took the key.
        fn key(self: *Self, keycode: u32, modifiers: u16) bool {
            _ = modifiers;
            self.keys += 1;
            return keycode == 'a';
        }

        /// Counts the typing and takes it.
        ///
        /// - `self`: the probe.
        /// - `typed`: the text.
        /// - Returns: true.
        fn text(self: *Self, typed: []const u8) bool {
            self.typed += typed.len;
            return true;
        }
    };
    var probe: Probe = .{};
    const responder = KeyResponder.init(Probe, &probe, Probe.key, Probe.text);
    try std.testing.expect(responder.keyDown('a', 0));
    try std.testing.expect(!responder.keyDown('b', 1));
    try std.testing.expect(responder.typeText("hé"));
    try std.testing.expectEqual(@as(u32, 2), probe.keys);
    try std.testing.expectEqual(@as(usize, 3), probe.typed);
}
