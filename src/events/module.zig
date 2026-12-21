//! Events barrel: the main run loop, which anything on any thread wakes, and
//! the bridge from zigrx's streams to it.
//!
//! Pure Zig over `std`, zigtask (`task`) and zigrx, below every ziggui module:
//! `views`, `observable`, `sdl` and apps wake it and send into its subjects,
//! and the SDL runtime's loop takes what woke it. The loop's driver, and what
//! wakes it from its wait, stay in `sdl`.

const std = @import("std");
const log = std.log.scoped(.ziggui_events_module);

/// A short lock that spins, for state held only to copy or swap (`TaskQueue`, `Observable`).
pub const SpinLock = @import("spin_lock.zig").SpinLock;
/// What woke the main run loop since its last take (`RunLoop.takeWakes`): a change, work.
pub const RunLoopWakes = @import("run_loop_wakes.zig").RunLoopWakes;
/// The main run loop (`RunLoop.main`): `wake()` from any thread, `take` on the UI thread, `scheduler()` for zigrx.
pub const RunLoop = @import("run_loop.zig").RunLoop;
/// The main run loop as a zigrx scheduler, over zigtask's main queue (`RunLoop.main.scheduler()`).
pub const RunLoopScheduler = @import("run_loop_scheduler.zig").RunLoopScheduler;
/// The process's zigrx runtime, started with the loop (`Rx.shared()`).
pub const Rx = @import("rx.zig").Rx;
/// A stream any thread sends values into, Combine's `PassthroughSubject`.
pub const PassthroughSubject = @import("passthrough_subject.zig").PassthroughSubject;
/// A value any thread sets and anyone reads or follows, Combine's `CurrentValueSubject`.
pub const CurrentValueSubject = @import("current_value_subject.zig").CurrentValueSubject;
/// Where an event's replies land, owned by the stream that asks (`ReplySubject`).
pub const EventReplySlot = @import("event_reply_slot.zig").EventReplySlot;
/// The answer an event asks of whoever hears it (`handle`, `isHandled`), carried in the event.
pub const EventReply = @import("event_reply.zig").EventReply;
/// A stream of events that ask for an answer: `ask` sends one and returns whether it was handled.
pub const ReplySubject = @import("reply_subject.zig").ReplySubject;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
