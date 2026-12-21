//! Device-owner authentication, after LocalAuthentication's `LAContext`:
//! an app-owned value that asks the installed `AuthenticationBackend`
//! whether Touch ID can be used and shows the system's prompt. The prompt's
//! answer lands on the platform's thread, which tells the contexts
//! (`noteReply`); on the UI thread, at the next pass, the waiting context
//! takes it and sends it (`resultsPublisher`), and `status` reads it. With no
//! backend (headless, in tests, an OS whose backend is not written yet)
//! nothing is available and an app offers its password alone.
//!
//! The answer is the app's to act on: it proves the owner is present, it is
//! not a key. An app that keeps a secret behind it (a key in `Keychain`)
//! reads that secret only after its answer is `.succeeded`.

const std = @import("std");
const log = std.log.scoped(.ziggui_authentication_context);
const mod = @import("module.zig");
const views = @import("../module.zig");
const events = @import("events");
const task = @import("task");

/// Where an evaluation stands.
pub const AuthenticationStatus = union(enum) {
    const Self = @This();

    /// None asked for (or `reset` since).
    idle,
    /// The system's prompt is up.
    waiting,
    /// The owner proved who they are.
    succeeded,
    /// It did not succeed, and why.
    failed: mod.AuthenticationFailure,
};

/// One app's authentication: at most one prompt at a time. Its `.succeeded`
/// proves the owner is present; a key the app keeps in `Keychain` is what to
/// read then.
pub const AuthenticationContext = struct {
    const Self = @This();

    /// The backend every context asks, installed by the SDL runtime as its
    /// loop starts; null headless and in tests, unless a test installs one.
    var installed_backend: ?*const mod.AuthenticationBackend = null;
    /// The contexts with a prompt up, whose answers a reply collects.
    var waiting_contexts: views.FollowedList(Self, "waiting", Self.collect) = .{};

    /// The prompt's fallback button, LAContext's `localizedFallbackTitle`:
    /// null for the system's "Use Password…", empty to hide it. Under
    /// `.biometrics` the button hands the owner back to the app
    /// (`.userFallback`), whose own way in it should name ("Use Master
    /// Password"); under `.deviceOwner` the system asks for the login password
    /// itself. Read by `evaluate`.
    localized_fallback_title: ?[]const u8 = null,
    /// The backend the pending request belongs to.
    backend: ?*const mod.AuthenticationBackend = null,
    /// The request the prompt answers, while it is up.
    request: ?*anyopaque = null,
    /// Where it stands, as the last answer taken left it.
    state: AuthenticationStatus = .idle,
    /// Each evaluation's answer, sent on the UI thread.
    results: events.PassthroughSubject(AuthenticationStatus) = .{},
    /// Its place among the contexts with a prompt up.
    waiting: views.FollowedLink(Self) = .{},

    /// A context with nothing asked.
    ///
    /// - Returns: the context.
    pub fn init() Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const self = Self{};
        return self;
    }

    /// Closes a prompt still up and lets its request go.
    ///
    /// - `self`: the context.
    pub fn deinit(self: *Self) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        self.invalidate();
        self.results.deinit();
    }

    /// Each evaluation's answer (`.succeeded`, or `.failed` and why), sent on
    /// the UI thread at the pass after the owner answers. An app keeping a
    /// secret behind it reads the secret as `.succeeded` arrives.
    ///
    /// - `self`: the context.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime
    ///   (`ziggui.Rx`); `error.OutOfMemory`.
    pub fn resultsPublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.PassthroughSubject(AuthenticationStatus).Publisher {
        return self.results.publisher();
    }

    /// Where the evaluation stands: `.waiting` while the prompt is up, its
    /// answer once taken, until the next `evaluate` or `reset`.
    ///
    /// - `self`: the context.
    /// - Returns: the status.
    pub fn status(self: *const Self) AuthenticationStatus {
        return self.state;
    }

    /// Tells the contexts an answer landed; a backend calls it from its own
    /// thread as a prompt is answered. The waiting contexts take their
    /// answers on the UI thread at the next pass (a zigtask callback, which
    /// wakes the loop).
    pub fn noteReply() void {
        waiting_contexts.requestWalk();
    }

    /// Installs the backend contexts ask; the SDL runtime calls this as its
    /// loop starts and ends.
    ///
    /// - `backend`: the platform's authentication; null for none.
    pub fn setBackend(backend: ?*const mod.AuthenticationBackend) void {
        installed_backend = backend;
    }

    /// Whether `policy` can be evaluated now, prompting no one.
    ///
    /// - `self`: the context.
    /// - `policy`: the policy.
    /// - Returns: available, or why not; not available without a backend.
    pub fn canEvaluate(self: *const Self, policy: mod.AuthenticationPolicy) mod.AuthenticationAvailability {
        _ = self;
        const backend = installed_backend orelse return .notAvailable;
        return backend.availability(policy);
    }

    /// The biometry the device has, prompting no one.
    ///
    /// - `self`: the context.
    /// - Returns: the biometry; none without a backend.
    pub fn biometryType(self: *const Self) mod.BiometryType {
        _ = self;
        const backend = installed_backend orelse return .none;
        return backend.biometry_type();
    }

    /// Shows the system's prompt, closing one still up; `status` then reads
    /// `.waiting` until the owner answers, and the answer is sent
    /// (`resultsPublisher`). With no backend, or a prompt that cannot show,
    /// the failure is sent at once.
    ///
    /// - `self`: the context.
    /// - `policy`: what the owner must prove.
    /// - `reason`: why, finishing the prompt's "<app> is trying to …" ("unlock vault").
    pub fn evaluate(self: *Self, policy: mod.AuthenticationPolicy, reason: []const u8) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        self.invalidate();
        const backend = installed_backend orelse return self.settle(.{ .failed = .notAvailable });
        const request = backend.begin(policy, if (reason.len == 0) "authenticate" else reason, self.localized_fallback_title) orelse {
            log.warn("the authentication prompt could not be shown", .{});
            return self.settle(.{ .failed = .other });
        };
        self.backend = backend;
        self.request = request;
        self.state = .waiting;
        waiting_contexts.add(self);
    }

    /// Whether the prompt is up.
    ///
    /// - `self`: the context.
    /// - Returns: true while waiting for the owner.
    pub fn isWaiting(self: *const Self) bool {
        return self.request != null;
    }

    /// Closes the prompt if it is up (LAContext's `invalidate`) and forgets
    /// the status.
    ///
    /// - `self`: the context.
    pub fn invalidate(self: *Self) void {
        if (self.request) |request| {
            log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
            if (self.backend) |backend| backend.cancel(request);
            waiting_contexts.remove(self);
        }
        self.request = null;
        self.backend = null;
        self.state = .idle;
    }

    /// Forgets a status read, once the app has acted on it; a prompt still
    /// up stays up.
    ///
    /// - `self`: the context.
    pub fn reset(self: *Self) void {
        if (self.request == null) self.state = .idle;
    }

    /// Takes the prompt's answer once it has landed, and sends it.
    ///
    /// - `self`: the context.
    /// - Returns: whether it landed.
    fn take(self: *Self) bool {
        const request = self.request orelse return false;
        const backend = self.backend orelse return false;
        const result = backend.take(request) orelse return false;
        waiting_contexts.remove(self);
        self.request = null;
        self.backend = null;
        self.settle(switch (result) {
            .succeeded => .succeeded,
            .failed => |failure| .{ .failed = failure },
        });
        return true;
    }

    /// Records an answer and sends it.
    ///
    /// - `self`: the context.
    /// - `answer`: the answer.
    fn settle(self: *Self, answer: AuthenticationStatus) void {
        self.state = answer;
        self.results.send(answer);
    }

    /// Takes a waiting context's answer if it landed, on the UI thread
    /// (`noteReply`).
    ///
    /// - `self`: the context.
    fn collect(self: *Self) void {
        _ = self.take();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

/// Records the answers a test hears.
const Answers = struct {
    const Self = @This();

    /// The answers, in order.
    seen: [4]AuthenticationStatus = undefined,
    /// How many arrived.
    count: usize = 0,

    /// Records an answer.
    ///
    /// - `self`: the record.
    /// - `answer`: the answer.
    pub fn call(self: *Self, answer: AuthenticationStatus) void {
        self.seen[self.count] = answer;
        self.count += 1;
    }
};

test "authentication: nothing is available without a backend, and the failure is sent at once" {
    const rx = events.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    AuthenticationContext.setBackend(null);
    var context = AuthenticationContext.init();
    defer context.deinit();
    var answers: Answers = .{};
    var subscription = try (try context.resultsPublisher()).forEach(&answers);
    defer subscription.release();
    try std.testing.expectEqual(mod.AuthenticationAvailability.notAvailable, context.canEvaluate(.biometrics));
    try std.testing.expectEqual(mod.BiometryType.none, context.biometryType());
    context.evaluate(.biometrics, "unlock");
    try std.testing.expectEqual(AuthenticationStatus{ .failed = .notAvailable }, context.status());
    try std.testing.expectEqual(@as(usize, 1), answers.count);
}

test "authentication: the prompt's answer is sent at the pass after it lands, once" {
    const rx = events.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    const fake = mod.TestAuthentication.install();
    defer fake.uninstall();
    var context = AuthenticationContext.init();
    defer context.deinit();
    var answers: Answers = .{};
    var subscription = try (try context.resultsPublisher()).forEach(&answers);
    defer subscription.release();
    try std.testing.expectEqual(mod.AuthenticationAvailability.available, context.canEvaluate(.biometrics));
    try std.testing.expectEqual(mod.BiometryType.touchId, context.biometryType());

    context.evaluate(.biometrics, "unlock vault");
    try std.testing.expectEqualStrings("unlock vault", fake.reason());
    try std.testing.expectEqual(@as(?[]const u8, null), fake.fallbackTitle());
    try std.testing.expectEqual(AuthenticationStatus.waiting, context.status());
    try std.testing.expect(context.isWaiting());
    fake.answer(.succeeded);
    try std.testing.expectEqual(@as(usize, 0), answers.count);
    task.Task.drain();
    try std.testing.expectEqual(@as(usize, 1), answers.count);
    try std.testing.expectEqual(AuthenticationStatus.succeeded, answers.seen[0]);
    try std.testing.expectEqual(AuthenticationStatus.succeeded, context.status());
    task.Task.drain();
    try std.testing.expectEqual(@as(usize, 1), answers.count);
    context.reset();
    try std.testing.expectEqual(AuthenticationStatus.idle, context.status());

    context.evaluate(.biometrics, "unlock vault");
    fake.answer(.{ .failed = .userCancel });
    task.Task.drain();
    try std.testing.expectEqual(AuthenticationStatus{ .failed = .userCancel }, answers.seen[1]);
}

test "authentication: the fallback button's title reaches the prompt" {
    const fake = mod.TestAuthentication.install();
    defer fake.uninstall();
    var context = AuthenticationContext.init();
    defer context.deinit();
    context.localized_fallback_title = "Use Master Password";
    context.evaluate(.biometrics, "unlock");
    try std.testing.expectEqualStrings("Use Master Password", fake.fallbackTitle().?);
    context.localized_fallback_title = "";
    context.evaluate(.biometrics, "unlock");
    try std.testing.expectEqualStrings("", fake.fallbackTitle().?);
}

test "authentication: invalidate closes the prompt and a new evaluate replaces it" {
    const fake = mod.TestAuthentication.install();
    defer fake.uninstall();
    var context = AuthenticationContext.init();
    defer context.deinit();
    context.evaluate(.deviceOwner, "unlock");
    context.evaluate(.deviceOwner, "unlock again");
    try std.testing.expectEqual(@as(usize, 1), fake.cancelled);
    try std.testing.expect(fake.isUp());
    context.invalidate();
    try std.testing.expectEqual(@as(usize, 2), fake.cancelled);
    try std.testing.expect(!fake.isUp());
    try std.testing.expectEqual(AuthenticationStatus.idle, context.status());
}
