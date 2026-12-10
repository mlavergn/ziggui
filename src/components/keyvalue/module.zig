//! The key-value component: an editor of name/value rows (headers, environment
//! variables), each row a name field, a value field and a remove button, with
//! an add button under them, over app-owned rows that keep their fields'
//! addresses as rows come and go.

const std = @import("std");
const log = std.log.scoped(.ziggui_keyvalue_module);

/// One row of a `KeyValueEditor`: its name and value fields, on the heap.
pub const KeyValueRow = @import("key_value_state.zig").KeyValueRow;
/// What a `KeyValueEditor` edits: name/value rows (`setPairs`, `pairs`, `add`, `remove`, `count`).
pub const KeyValueState = @import("key_value_state.zig").KeyValueState;
/// An editor of name/value rows with an Add button.
pub const KeyValueEditor = @import("key_value_editor.zig").KeyValueEditor;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("key_value_state.zig");
    _ = @import("key_value_editor.zig");
}
