//! A web page modeled on SwiftUI's `WebPage`: loaded, navigated and heard
//! from by the app, its view shown by `WebView`. The platform web view
//! behind it comes from the installed `WebPageBackend`, made on first need,
//! so a page can be set up before the window opens.

const std = @import("std");
const log = std.log.scoped(.ziggui_web_page);
const mod = @import("module.zig");
const views = @import("../module.zig");
const events = @import("events");

/// What the platform web view reports with `WebPage.update`: everything the
/// page shows about itself, borrowed for the call.
pub const WebPageState = struct {
    const Self = @This();

    /// The address of the page showing now (after any link followed).
    url: []const u8 = "",

    /// The page's title.
    title: []const u8 = "",

    /// Why the last load failed, or empty once a load has committed.
    failure: []const u8 = "",

    /// The history has a page before this one.
    can_go_back: bool = false,

    /// The history has a page after this one.
    can_go_forward: bool = false,

    /// A load is under way.
    loading: bool = false,
};

/// A message a page posted to one of its bridges, borrowed from the platform
/// for the call: the app copies what it keeps.
pub const WebPageMessage = struct {
    const Self = @This();

    /// The bridge's name (`window.webkit.messageHandlers.<name>` on macOS).
    bridge: []const u8,

    /// The message's body, a string.
    body: []const u8,
};

/// What `WebPage.onMessage` calls with each message: a method and the
/// context it is called on, as `Callback` is for a tap.
pub const WebPageMessageCallback = struct {
    const Self = @This();

    /// What `function` gets back.
    context: ?*anyopaque = null,

    /// The handler, given each message.
    function: *const fn (?*anyopaque, WebPageMessage) void,

    /// Wraps a method taking a typed context pointer and a message.
    ///
    /// - `T`: the context's type.
    /// - `context`: the context; it must outlive the page's use of the callback.
    /// - `method`: the method called with it and each message.
    /// - Returns: the callback.
    pub fn init(comptime T: type, context: *T, comptime method: fn (*T, WebPageMessage) void) Self {
        const self = Self{ .context = context, .function = struct {
            const Self = @This();

            /// Calls `method` on the context with the message.
            ///
            /// - `pointer`: the context.
            /// - `message`: the message.
            fn call(pointer: ?*anyopaque, message: WebPageMessage) void {
                method(@ptrCast(@alignCast(pointer.?)), message);
            }
        }.call };
        return self;
    }

    /// Calls the handler with `message`.
    ///
    /// - `self`: the callback.
    /// - `message`: the message, borrowed for the call.
    pub fn call(self: *const Self, message: WebPageMessage) void {
        self.function(self.context, message);
    }
};

/// A web page the app owns, like a `Player`: its address must stay put while
/// views show it, since the platform page reports back to it. Call it from
/// the UI thread; its callbacks run there too, inside the platform's
/// notification, mostly while the loop pumps events, between frames. The
/// build that first shows the page is the exception: making the platform page
/// loads the address asked for, and the platform may report it at once, so
/// `onChange` may run during that build. A callback may free the page.
pub const WebPage = struct {
    const Self = @This();

    /// Owns the addresses, names and texts the page keeps.
    allocator: std.mem.Allocator,

    /// The platform page, once made.
    handle: ?*anyopaque = null,

    /// The backend `handle` came from (it frees it, even after the runtime
    /// has gone).
    backend: ?*const mod.WebPageBackend = null,

    /// The last address `load` asked for, which a page made later loads.
    requested_url: ?[:0]u8 = null,

    /// The first address `load` was ever asked for: the origin the bridges
    /// hear, told to the platform page as it is made (or at once, when it is
    /// made already), so an address asked for later, even before the page
    /// exists, never inherits that trust.
    trusted_url: ?[:0]u8 = null,

    /// Why the platform refused the last address asked for ("Not an
    /// address: …"), until it accepts one; kept apart from what the
    /// platform reports, which knows nothing of it.
    refusal: []u8 = &.{},

    /// The platform would not make a page: it is not asked again.
    create_refused: bool = false,

    /// The bridges asked for, which a page made later registers.
    bridges: std.ArrayList([:0]u8) = .empty,

    /// What a change of address, title, history or failure calls.
    on_change: ?views.Callback = null,

    /// What a bridge message calls.
    on_message: ?WebPageMessageCallback = null,

    /// What a request to open an address in a new window calls; null loads it here.
    on_open_request: ?mod.WebPageOpenCallback = null,

    /// What each report on the page's downloads calls; null for none.
    on_download: ?mod.WebPageDownloadCallback = null,

    /// Each bridge message, sent as it arrives (`messagesPublisher`).
    messages: events.PassthroughSubject(WebPageMessage) = .{},

    /// Each request to open an address in a new window (`openRequestsPublisher`).
    open_requests: events.PassthroughSubject([]const u8) = .{},

    /// Each report on the page's downloads (`downloadsPublisher`).
    downloads: events.PassthroughSubject(mod.WebPageDownload) = .{},

    /// The address showing, as the platform last reported it.
    current_url: []u8 = &.{},

    /// The title, as the platform last reported it.
    current_title: []u8 = &.{},

    /// Why the last load failed, as the platform last reported it.
    current_failure: []u8 = &.{},

    /// The history has a page before this one.
    can_go_back: bool = false,

    /// The history has a page after this one.
    can_go_forward: bool = false,

    /// A load is under way, as the platform last reported it.
    loading: bool = false,

    /// The media playback volume asked for (0 to 1), which a page made later gets too.
    media_volume: f32 = 1,

    /// Whether developer tools may attach to the page; a page made later gets it too.
    inspectable: bool = false,

    /// Whether the page's own developer tools are on; a page made later gets it too.
    developer_tools: bool = false,

    /// Whether the page keeps its website data (cookies, caches, storage) in
    /// memory only, as private browsing does; read when the platform page is made.
    ephemeral: bool = false,

    /// What the page names itself after the platform's user agent
    /// (`setApplicationName`), or null for the platform's own; read when the
    /// platform page is made.
    application_name: ?[:0]u8 = null,

    /// The backend new pages use, installed by the SDL runtime as its loop
    /// starts; null headless and in tests, unless a test installs one.
    var installed_backend: ?*const mod.WebPageBackend = null;

    /// A page with nothing loaded.
    ///
    /// - `allocator`: owns what the page keeps.
    /// - Returns: the page.
    pub fn init(allocator: std.mem.Allocator) Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const self = Self{ .allocator = allocator };
        return self;
    }

    /// Takes the page's view out of the window and frees the page.
    ///
    /// - `self`: the page.
    pub fn deinit(self: *Self) void {
        if (self.handle) |handle| self.backend.?.destroy(handle);
        if (self.requested_url) |requested| self.allocator.free(requested);
        if (self.trusted_url) |trusted| self.allocator.free(trusted);
        if (self.application_name) |name| self.allocator.free(name);
        self.allocator.free(self.refusal);
        for (self.bridges.items) |name| self.allocator.free(name);
        self.bridges.deinit(self.allocator);
        self.allocator.free(self.current_url);
        self.allocator.free(self.current_title);
        self.allocator.free(self.current_failure);
        self.messages.deinit();
        self.open_requests.deinit();
        self.downloads.deinit();
        self.* = .{ .allocator = self.allocator };
    }

    /// Installs the backend pages are made with; the SDL runtime calls this
    /// as its loop starts and ends. A page keeps the backend it was made with.
    ///
    /// - `backend`: the platform web view; null for none.
    pub fn setBackend(backend: ?*const mod.WebPageBackend) void {
        installed_backend = backend;
    }

    /// Loads the page at `url` (`https://…`, `file:///…`, a `data:` URL).
    /// Without a platform page yet, the one made later loads it. An address
    /// the platform cannot parse becomes the failure. The first address ever
    /// asked for is the origin the bridges hear.
    ///
    /// - `self`: the page.
    /// - `address`: the address.
    /// - Returns: nothing; propagates allocation failure.
    pub fn load(self: *Self, address: []const u8) std.mem.Allocator.Error!void {
        const copy = try self.allocator.dupeSentinel(u8, address, 0);
        if (self.trusted_url == null) {
            self.trusted_url = self.allocator.dupeSentinel(u8, address, 0) catch |err| {
                self.allocator.free(copy);
                return err;
            };
            if (self.handle) |handle| self.backend.?.trust(handle, self.trusted_url.?);
        }
        // `address` may be the old one's own bytes (`load(page.url())`): only
        // the copy is read from here on.
        if (self.requested_url) |old| self.allocator.free(old);
        self.requested_url = copy;
        if (self.handle) |handle| try self.loadNow(handle, copy);
    }

    /// Goes back one page in the history, if it can.
    ///
    /// - `self`: the page.
    pub fn goBack(self: *Self) void {
        self.clearRefusal();
        if (self.handle) |handle| self.backend.?.go_back(handle);
    }

    /// Goes forward one page in the history, if it can.
    ///
    /// - `self`: the page.
    pub fn goForward(self: *Self) void {
        self.clearRefusal();
        if (self.handle) |handle| self.backend.?.go_forward(handle);
    }

    /// Loads the page showing again.
    ///
    /// - `self`: the page.
    pub fn reload(self: *Self) void {
        self.clearRefusal();
        if (self.handle) |handle| self.backend.?.reload(handle);
    }

    /// Lets the page post messages to the app under `name`, which
    /// `onMessage` hears. Only the main frame of the first page this one
    /// loaded is heard, so an address typed in later cannot reach the app.
    /// Registering a name again replaces it.
    ///
    /// - `self`: the page.
    /// - `name`: the name the page posts to.
    /// - Returns: nothing; propagates allocation failure.
    pub fn addBridge(self: *Self, name: []const u8) std.mem.Allocator.Error!void {
        for (self.bridges.items) |existing| {
            if (std.mem.eql(u8, existing, name)) {
                if (self.handle) |handle| self.backend.?.add_bridge(handle, existing);
                return;
            }
        }
        const copy = try self.allocator.dupeSentinel(u8, name, 0);
        errdefer self.allocator.free(copy);
        try self.bridges.append(self.allocator, copy);
        if (self.handle) |handle| self.backend.?.add_bridge(handle, copy);
    }

    /// Sets how loud the page's video and audio play (0 silent, 1 as the page
    /// plays them), apart from the system's volume; a page made later gets it
    /// too. Where the platform cannot (`mediaVolumeSupported` false) the level
    /// is only kept. On macOS it is WebKit's INTERNAL API
    /// (`WKPageSetMediaVolume`), built in only when the app opts in with
    /// `AppOptions.webkit_private_api`: unsupported, liable to change in any
    /// macOS release, and grounds for Mac App Store rejection.
    ///
    /// - `self`: the page.
    /// - `level`: the volume; clamped to 0…1.
    pub fn setMediaVolume(self: *Self, level: f32) void {
        self.media_volume = std.math.clamp(level, 0, 1);
        const handle = self.handle orelse return;
        const apply = self.backend.?.set_media_volume orelse return;
        apply(handle, self.media_volume);
    }

    /// Keeps the page's website data — cookies, caches, local storage — in
    /// memory only, shared with the other ephemeral pages and gone when the
    /// app quits, as a private browsing window does; nothing reaches the disk.
    /// Takes effect when the platform page is made (the first `nativeView`),
    /// so call it before the page is first shown; later, it is logged and ignored.
    ///
    /// - `self`: the page.
    /// - `ephemeral`: whether its data stays in memory.
    pub fn setEphemeral(self: *Self, ephemeral: bool) void {
        if (self.handle != null and self.ephemeral != ephemeral) {
            log.warn("a page's website data store is chosen when it is made; this one is made already", .{});
            return;
        }
        self.ephemeral = ephemeral;
    }

    /// Names the app at the end of the user agent the page sends and shows
    /// (`navigator.userAgent`), after the platform's own engine tokens: a
    /// browser passes its product and version (`Version/27.2 Safari/605.1.15`),
    /// which sites' video players look for. Empty keeps the platform's own.
    /// Takes effect when the platform page is made (the first `nativeView`),
    /// so call it before the page is first shown; later, it is logged and
    /// ignored. macOS's `WKWebView` applies it; the other platforms keep it.
    ///
    /// - `self`: the page.
    /// - `name`: the product tokens, as the user agent ends with them.
    /// - Returns: nothing; propagates allocation failure, keeping the name it had.
    pub fn setApplicationName(self: *Self, name: []const u8) std.mem.Allocator.Error!void {
        if (self.handle != null) {
            log.warn("a page's user agent is chosen when it is made; this one is made already", .{});
            return;
        }
        const copy: ?[:0]u8 = if (name.len == 0) null else try self.allocator.dupeSentinel(u8, name, 0);
        if (self.application_name) |old| self.allocator.free(old);
        self.application_name = copy;
    }

    /// Lets the platform's developer tools attach to the page, to read its
    /// console (script and media errors), network and elements: on macOS
    /// Safari's Web Inspector, through its Develop menu (public API, macOS
    /// 13.3). Off by default, as in WebKit; a page made later gets it too.
    ///
    /// - `self`: the page.
    /// - `inspectable`: whether they may.
    pub fn setInspectable(self: *Self, inspectable: bool) void {
        self.inspectable = inspectable;
        const handle = self.handle orelse return;
        const apply = self.backend.?.set_inspectable orelse return;
        apply(handle, inspectable);
    }

    /// Turns the page's own developer tools on or off: Inspect Element in its
    /// context menu, and a Web Inspector `showInspector` opens in a window of
    /// the app's. Unlike `setInspectable`, nothing outside the app lists the
    /// page. On macOS WebKit's INTERNAL API, built in only with
    /// `AppOptions.webkit_private_api` — never in a Mac App Store build; see
    /// `developerToolsSupported`. Off by default; a page made later gets it too.
    ///
    /// - `self`: the page.
    /// - `enabled`: whether they are on.
    pub fn setDeveloperTools(self: *Self, enabled: bool) void {
        self.developer_tools = enabled;
        const handle = self.handle orelse return;
        const apply = self.backend.?.set_developer_tools orelse return;
        apply(handle, enabled);
    }

    /// Shows the page's Web Inspector (its elements, console, network,
    /// sources), when its developer tools are on; nothing otherwise, or before
    /// the page is shown.
    ///
    /// - `self`: the page.
    pub fn showInspector(self: *Self) void {
        if (!self.developer_tools) return;
        const handle = self.handle orelse return;
        const show = self.backend.?.show_inspector orelse return;
        show(handle);
    }

    /// Runs `script` in the page showing — the body of an async function, so
    /// it may `await` and must `return` its value — and calls `callback` once
    /// with that value as JSON. It runs in a script world of the app's own:
    /// it sees the page's document, never the page's variables, and the
    /// page's scripts cannot see or change it. Before the page is first
    /// shown, or where scripts cannot run (`scriptsSupported`), `callback` is
    /// called at once with the failure.
    ///
    /// - `self`: the page.
    /// - `script`: the function body.
    /// - `callback`: called once, on the UI thread, at the latest as the page is freed (then with a failure); its context must outlive that call.
    /// - Returns: nothing; propagates allocation failure, having called nothing.
    pub fn evaluate(self: *Self, script: []const u8, callback: mod.WebPageScriptCallback) std.mem.Allocator.Error!void {
        const handle = self.handle orelse return callback.call(.{ .failure = "The page has not been shown yet." });
        const run = self.backend.?.evaluate_script orelse return callback.call(.{ .failure = "Scripts cannot run on this platform." });
        // The script's value comes back as JSON text whatever it is, so every
        // backend hands over one string (undefined, a function: `null`).
        const head = "const zigguiValue = await (async () => {\n";
        const tail = "\n})();\nreturn JSON.stringify(zigguiValue === undefined ? null : zigguiValue);";
        const wrapped = try self.allocator.allocSentinel(u8, head.len + script.len + tail.len, 0);
        defer self.allocator.free(wrapped);
        @memcpy(wrapped[0..head.len], head);
        @memcpy(wrapped[head.len..][0..script.len], script);
        @memcpy(wrapped[head.len + script.len ..], tail);
        run(handle, wrapped, callback);
    }

    /// Pictures the page as it shows, at most `max_width` pixels wide, and
    /// calls `callback` once with the PNG. Before the page is first shown, or
    /// where it cannot be pictured (`snapshotsSupported`), `callback` is
    /// called at once with the failure. A page the window is not showing may
    /// come back blank.
    ///
    /// - `self`: the page.
    /// - `max_width`: the widest picture wanted, in pixels; 0 for the page's own size.
    /// - `callback`: called once, on the UI thread, at the latest as the page is freed (then with a failure); its context must outlive that call.
    pub fn snapshot(self: *Self, max_width: u32, callback: mod.WebPageSnapshotCallback) void {
        const handle = self.handle orelse return callback.call(.{ .failure = "The page has not been shown yet." });
        const take = self.backend.?.take_snapshot orelse return callback.call(.{ .failure = "Pages cannot be pictured on this platform." });
        take(handle, max_width, callback);
    }

    /// Whether this platform's web view runs an app's scripts (`evaluate`).
    ///
    /// - Returns: true when the installed backend runs them.
    pub fn scriptsSupported() bool {
        const backend = installed_backend orelse return false;
        return backend.evaluate_script != null;
    }

    /// Whether this platform's web view pictures its page (`snapshot`).
    ///
    /// - Returns: true when the installed backend pictures it.
    pub fn snapshotsSupported() bool {
        const backend = installed_backend orelse return false;
        return backend.take_snapshot != null;
    }

    /// Whether a load is under way.
    ///
    /// - `self`: the page.
    /// - Returns: true while the platform reports one.
    pub fn isLoading(self: *const Self) bool {
        return self.loading;
    }

    /// Whether this platform's web view has developer tools an app can turn
    /// on (`setDeveloperTools`), so it offers them only where they work.
    ///
    /// - Returns: true when the installed backend has them.
    pub fn developerToolsSupported() bool {
        const backend = installed_backend orelse return false;
        return backend.set_developer_tools != null and backend.show_inspector != null;
    }

    /// The media playback volume asked for.
    ///
    /// - `self`: the page.
    /// - Returns: the level, 0…1.
    pub fn mediaVolume(self: *const Self) f32 {
        return self.media_volume;
    }

    /// Whether this platform's web view can set a page's media volume, so an
    /// app shows a volume control only where it works.
    ///
    /// - Returns: true when the installed backend sets it.
    pub fn mediaVolumeSupported() bool {
        const backend = installed_backend orelse return false;
        return backend.set_media_volume != null;
    }

    /// Sets what a change of address, title, history or failure calls.
    ///
    /// - `self`: the page.
    /// - `callback`: the callback, or null for none; replaces any earlier one.
    pub fn onChange(self: *Self, callback: ?views.Callback) void {
        self.on_change = callback;
    }

    /// Sets what each bridge message calls.
    ///
    /// - `self`: the page.
    /// - `callback`: the callback, or null for none; replaces any earlier one.
    pub fn onMessage(self: *Self, callback: ?WebPageMessageCallback) void {
        self.on_message = callback;
    }

    /// Sets what the page's requests to open an address in a new window
    /// (`target="_blank"`, `window.open`) call; without one, the address
    /// loads in this page.
    ///
    /// - `self`: the page.
    /// - `callback`: the callback, or null for none; replaces any earlier one.
    pub fn onOpenRequest(self: *Self, callback: ?mod.WebPageOpenCallback) void {
        self.on_open_request = callback;
    }

    /// Sets what each report on the page's downloads calls: a download starts
    /// (into the user's Downloads folder, under a name of its own), finishes,
    /// or fails. Downloads run whether or not anything listens.
    ///
    /// - `self`: the page.
    /// - `callback`: the callback, or null for none; replaces any earlier one.
    pub fn onDownload(self: *Self, callback: ?mod.WebPageDownloadCallback) void {
        self.on_download = callback;
    }

    /// Each message the page posts to a bridge, sent as the platform reports
    /// it (on the UI thread, with `onMessage`'s callback); its text is
    /// borrowed for the delivery only.
    ///
    /// - `self`: the page.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime
    ///   (`ziggui.Rx`); `error.OutOfMemory`.
    pub fn messagesPublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.PassthroughSubject(WebPageMessage).Publisher {
        return self.messages.publisher();
    }

    /// Each address the page asks to open in a new window (a `target="_blank"`
    /// link, `window.open`), sent as the platform reports it, with
    /// `onOpenRequest`'s callback; borrowed for the delivery only.
    ///
    /// - `self`: the page.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime;
    ///   `error.OutOfMemory`.
    pub fn openRequestsPublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.PassthroughSubject([]const u8).Publisher {
        return self.open_requests.publisher();
    }

    /// Each report on the page's downloads, sent as the platform reports it,
    /// with `onDownload`'s callback; its text borrowed for the delivery only.
    ///
    /// - `self`: the page.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime;
    ///   `error.OutOfMemory`.
    pub fn downloadsPublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.PassthroughSubject(mod.WebPageDownload).Publisher {
        return self.downloads.publisher();
    }

    /// Takes the platform's report on one of the page's downloads (for
    /// backends): hands it to `onDownload`'s callback and wakes the window.
    ///
    /// - `self`: the page.
    /// - `report`: the report, borrowed for the call.
    pub fn reportDownload(self: *Self, report: mod.WebPageDownload) void {
        if (self.on_download) |callback| callback.call(report);
        self.downloads.send(report);
        events.RunLoop.main.wake();
    }

    /// Takes the platform's report that the page asked to open `url` in a new
    /// window (for backends): hands `address` to `onOpenRequest`'s callback
    /// and sends it (`openRequestsPublisher`); with neither listening, loads
    /// it here. Wakes the window.
    ///
    /// - `self`: the page.
    /// - `address`: the address, borrowed for the call.
    pub fn requestOpen(self: *Self, address: []const u8) void {
        if (self.on_open_request) |callback| {
            callback.call(address);
        } else if (!self.open_requests.hasSubscribers()) self.load(address) catch |err| log.warn("the address asked for was not loaded [{t}]", .{err});
        self.open_requests.send(address);
        events.RunLoop.main.wake();
    }

    /// The address of the page showing now; before the platform reports one,
    /// the address last asked for.
    ///
    /// - `self`: the page.
    /// - Returns: the address, valid until the next change; empty for none.
    pub fn url(self: *const Self) []const u8 {
        if (self.current_url.len > 0) return self.current_url;
        return if (self.requested_url) |requested| requested else "";
    }

    /// The title of the page showing now.
    ///
    /// - `self`: the page.
    /// - Returns: the title, valid until the next change; empty for none.
    pub fn title(self: *const Self) []const u8 {
        return self.current_title;
    }

    /// Why the last address asked for was refused, else why the last load
    /// failed (a bad host, a refused connection), else why there is no
    /// platform page (none on this platform, or it would not make one);
    /// empty otherwise.
    ///
    /// - `self`: the page.
    /// - Returns: the reason, valid until the next change.
    pub fn failure(self: *const Self) []const u8 {
        if (self.refusal.len > 0) return self.refusal;
        if (self.current_failure.len > 0) return self.current_failure;
        if (self.create_refused) return "The web view could not be made.";
        if (self.handle == null) if (installed_backend) |backend| if (backend.unsupported) |reason| return reason;
        return "";
    }

    /// Whether the history has a page before this one.
    ///
    /// - `self`: the page.
    /// - Returns: true when `goBack` can go.
    pub fn canGoBack(self: *const Self) bool {
        return self.can_go_back;
    }

    /// Whether the history has a page after this one.
    ///
    /// - `self`: the page.
    /// - Returns: true when `goForward` can go.
    pub fn canGoForward(self: *const Self) bool {
        return self.can_go_forward;
    }

    /// The platform view to place (`WebView` places it), making the platform
    /// page on first need and giving it the bridges, the origin they hear and
    /// the address asked for before it existed. A platform that refuses to
    /// make one is not asked again (`failure` says so).
    ///
    /// - `self`: the page; it must stay put from now on.
    /// - Returns: the view, or null with no backend or when it refused.
    pub fn nativeView(self: *Self) ?*anyopaque {
        if (self.handle) |handle| return self.backend.?.view(handle);
        if (self.create_refused) return null;
        const backend = installed_backend orelse return null;
        if (backend.unsupported != null) return null;
        const handle = backend.create(self) orelse {
            self.create_refused = true;
            self.notify();
            return null;
        };
        self.handle = handle;
        self.backend = backend;
        for (self.bridges.items) |name| backend.add_bridge(handle, name);
        if (backend.set_media_volume) |apply| if (self.media_volume != 1) apply(handle, self.media_volume);
        if (backend.set_inspectable) |apply| if (self.inspectable) apply(handle, true);
        if (backend.set_developer_tools) |apply| if (self.developer_tools) apply(handle, true);
        if (self.trusted_url) |trusted| backend.trust(handle, trusted);
        if (self.requested_url) |requested| self.loadNow(handle, requested) catch |err| log.warn("refusal not kept [{t}]", .{err});
        return backend.view(handle);
    }

    /// Takes the platform's report of the page (for backends): keeps copies of
    /// its address, title and failure, then calls `onChange` and wakes the
    /// window. A copy that cannot be made keeps the one before.
    ///
    /// - `self`: the page.
    /// - `state`: what the page shows now, borrowed for the call.
    pub fn update(self: *Self, state: WebPageState) void {
        Self.keep(self.allocator, &self.current_url, state.url);
        Self.keep(self.allocator, &self.current_title, state.title);
        Self.keep(self.allocator, &self.current_failure, state.failure);
        self.can_go_back = state.can_go_back;
        self.can_go_forward = state.can_go_forward;
        self.loading = state.loading;
        self.notify();
    }

    /// Takes a message the page posted to a bridge (for backends): calls
    /// `onMessage` with it and wakes the window.
    ///
    /// - `self`: the page.
    /// - `message`: the message, borrowed for the call.
    pub fn receive(self: *Self, message: WebPageMessage) void {
        if (self.on_message) |callback| callback.call(message);
        self.messages.send(message);
        events.RunLoop.main.wake();
    }

    /// Asks the platform page to load `url`; a refusal becomes the failure
    /// (a change), an accepted address clears an earlier refusal.
    ///
    /// - `self`: the page.
    /// - `handle`: the platform page.
    /// - `address`: the address, owned by the page.
    /// - Returns: nothing; propagates allocation failure.
    fn loadNow(self: *Self, handle: *anyopaque, address: [:0]const u8) std.mem.Allocator.Error!void {
        if (self.backend.?.load(handle, address)) return self.clearRefusal();
        const reason = try self.allocator.print("Not an address: {s}", .{address});
        self.allocator.free(self.refusal);
        self.refusal = reason;
        self.notify();
    }

    /// Forgets a refused address: the page moved on.
    ///
    /// - `self`: the page.
    fn clearRefusal(self: *Self) void {
        if (self.refusal.len == 0) return;
        self.allocator.free(self.refusal);
        self.refusal = &.{};
    }

    /// Calls `onChange` and wakes the window.
    ///
    /// - `self`: the page.
    fn notify(self: *Self) void {
        if (self.on_change) |callback| callback.function(callback.context);
        events.RunLoop.main.wake();
    }

    /// Replaces `slot`'s text with a copy of `text`, unless it is the same; a
    /// copy that cannot be made leaves the old text.
    ///
    /// - `allocator`: owns the text.
    /// - `slot`: where the text is kept.
    /// - `text`: the new text, borrowed.
    fn keep(allocator: std.mem.Allocator, slot: *[]u8, text: []const u8) void {
        if (std.mem.eql(u8, slot.*, text)) return;
        const copy = allocator.dupe(u8, text) catch |err| {
            log.warn("page text not kept [{t}]", .{err});
            return;
        };
        allocator.free(slot.*);
        slot.* = copy;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

/// A backend for the tests: records what the page asked of it, and reports
/// back through the page it was made for.
const TestBackend = struct {
    const Self = @This();

    /// The page `create` was given.
    var page: ?*WebPage = null;

    /// What the backend was asked, in order, in a fixed buffer.
    var calls: [256]u8 = undefined;

    /// How many bytes of `calls` are used.
    var calls_length: usize = 0;

    /// The marker handle `create` returns.
    var marker: u8 = 0;

    /// The backend.
    const backend: mod.WebPageBackend = .{
        .create = Self.create,
        .destroy = Self.destroy,
        .view = Self.view,
        .trust = Self.trust,
        .load = Self.load,
        .go_back = Self.goBack,
        .go_forward = Self.goForward,
        .reload = Self.reload,
        .add_bridge = Self.addBridge,
    };

    /// The backend, able to set a page's media volume.
    const volume_backend: mod.WebPageBackend = .{
        .create = Self.create,
        .destroy = Self.destroy,
        .view = Self.view,
        .trust = Self.trust,
        .load = Self.load,
        .go_back = Self.goBack,
        .go_forward = Self.goForward,
        .reload = Self.reload,
        .add_bridge = Self.addBridge,
        .set_media_volume = Self.setMediaVolume,
    };

    /// The backend, able to run scripts and picture its page.
    const script_backend: mod.WebPageBackend = .{
        .create = Self.create,
        .destroy = Self.destroy,
        .view = Self.view,
        .trust = Self.trust,
        .load = Self.load,
        .go_back = Self.goBack,
        .go_forward = Self.goForward,
        .reload = Self.reload,
        .add_bridge = Self.addBridge,
        .evaluate_script = Self.evaluateScript,
        .take_snapshot = Self.takeSnapshot,
    };

    /// The last media volume set, or null when none was.
    var media_volume: ?f32 = null;

    /// The last script run, copied.
    var script: [512]u8 = undefined;

    /// How many bytes of `script` are used.
    var script_length: usize = 0;

    /// The widest picture last asked for.
    var snapshot_width: u32 = 0;

    /// Records the script and answers with `"ran"` as its value.
    ///
    /// - `body`: the function body.
    /// - `callback`: called at once.
    fn evaluateScript(_: *anyopaque, body: [:0]const u8, callback: mod.WebPageScriptCallback) void {
        script_length = @min(body.len, script.len);
        @memcpy(script[0..script_length], body[0..script_length]);
        callback.call(.{ .json = "\"ran\"" });
    }

    /// Records the width and answers with a PNG signature as the picture.
    ///
    /// - `max_width`: the widest picture wanted.
    /// - `callback`: called at once.
    fn takeSnapshot(_: *anyopaque, max_width: u32, callback: mod.WebPageSnapshotCallback) void {
        snapshot_width = max_width;
        callback.call(.{ .png = "\x89PNG" });
    }

    /// Forgets what was asked.
    fn reset() void {
        page = null;
        calls_length = 0;
        refuse_create = false;
        media_volume = null;
    }

    /// What the backend was asked, in order.
    ///
    /// - Returns: the record.
    fn record() []const u8 {
        return calls[0..calls_length];
    }

    /// Appends `text` and a space to the record.
    ///
    /// - `text`: what was asked.
    fn note(text: []const u8) void {
        @memcpy(calls[calls_length..][0..text.len], text);
        calls[calls_length + text.len] = ' ';
        calls_length += text.len + 1;
    }

    /// Makes the marker page.
    ///
    /// - `for_page`: the page it reports to.
    /// - Returns: the marker.
    fn create(for_page: *WebPage) ?*anyopaque {
        Self.note("create");
        if (refuse_create) return null;
        page = for_page;
        return &marker;
    }

    /// Records the destroy.
    fn destroy(_: *anyopaque) void {
        Self.note("destroy");
    }

    /// The marker as the view.
    ///
    /// - Returns: the marker.
    fn view(_: *anyopaque) ?*anyopaque {
        return &marker;
    }

    /// Records the origin the bridges hear.
    ///
    /// - `url`: the address.
    fn trust(_: *anyopaque, url: [:0]const u8) void {
        Self.note("trust:");
        Self.note(url);
    }

    /// Whether `create` refuses.
    var refuse_create: bool = false;

    /// Records the load; refuses an address with a space.
    ///
    /// - `url`: the address.
    /// - Returns: false for an address with a space.
    fn load(_: *anyopaque, url: [:0]const u8) bool {
        Self.note(url);
        return std.mem.findScalar(u8, url, ' ') == null;
    }

    /// Records going back.
    fn goBack(_: *anyopaque) void {
        Self.note("back");
    }

    /// Records going forward.
    fn goForward(_: *anyopaque) void {
        Self.note("forward");
    }

    /// Records the reload.
    fn reload(_: *anyopaque) void {
        Self.note("reload");
    }

    /// Records the bridge.
    ///
    /// - `name`: its name.
    fn addBridge(_: *anyopaque, name: [:0]const u8) void {
        Self.note(name);
    }

    /// Records the media volume.
    ///
    /// - `volume`: the level.
    fn setMediaVolume(_: *anyopaque, volume: f32) void {
        Self.note("volume");
        media_volume = volume;
    }
};

/// What the tests' callbacks heard.
const TestListener = struct {
    const Self = @This();

    /// Copies a script's result.
    ///
    /// - `self`: the listener.
    /// - `result`: the result.
    fn ran(self: *Self, result: mod.WebPageScriptResult) void {
        self.keepAnswer(if (result.failure.len > 0) result.failure else result.json, result.failure.len > 0);
    }

    /// Copies a snapshot.
    ///
    /// - `self`: the listener.
    /// - `picture`: the snapshot.
    fn pictured(self: *Self, picture: mod.WebPageSnapshot) void {
        self.keepAnswer(if (picture.failure.len > 0) picture.failure else picture.png, picture.failure.len > 0);
    }

    /// Keeps `text` as the answer.
    ///
    /// - `self`: the listener.
    /// - `text`: the answer.
    /// - `failed`: whether it is a failure.
    fn keepAnswer(self: *Self, text: []const u8, failed: bool) void {
        @memcpy(self.answer[0..text.len], text);
        self.answer_length = text.len;
        self.answer_failed = failed;
    }

    /// How many changes were reported.
    changes: u32 = 0,

    /// The last message's body, copied.
    body: [32]u8 = undefined,

    /// How many bytes of `body` are used.
    body_length: usize = 0,

    /// The last script result or snapshot, copied (its failure, else its value).
    answer: [64]u8 = undefined,

    /// How many bytes of `answer` are used.
    answer_length: usize = 0,

    /// Whether the last answer was a failure.
    answer_failed: bool = false,

    /// Counts a change.
    ///
    /// - `self`: the listener.
    fn changed(self: *Self) void {
        self.changes += 1;
    }

    /// Copies the message's body.
    ///
    /// - `self`: the listener.
    /// - `message`: the message.
    fn heard(self: *Self, message: WebPageMessage) void {
        @memcpy(self.body[0..message.body.len], message.body);
        self.body_length = message.body.len;
    }
};

test {
    std.testing.refAllDecls(@This());
}

test "web page: without a backend it keeps what it was asked and goes nowhere" {
    WebPage.setBackend(null);
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    try page.load("https://example.com/");
    try page.addBridge("clipboard");
    page.goBack();
    page.reload();
    try std.testing.expectEqualStrings("https://example.com/", page.url());
    try std.testing.expect(!page.canGoBack() and !page.canGoForward());
    try std.testing.expect(page.nativeView() == null);
    try std.testing.expectEqualStrings("", page.failure());
}

test "web page: an unsupported backend is its failure" {
    const unsupported: mod.WebPageBackend = .{ .unsupported = "No web view here.", .create = TestBackend.create, .destroy = TestBackend.destroy, .view = TestBackend.view, .trust = TestBackend.trust, .load = TestBackend.load, .go_back = TestBackend.goBack, .go_forward = TestBackend.goForward, .reload = TestBackend.reload, .add_bridge = TestBackend.addBridge };
    WebPage.setBackend(&unsupported);
    defer WebPage.setBackend(null);
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    try std.testing.expect(page.nativeView() == null);
    try std.testing.expectEqualStrings("No web view here.", page.failure());
}

test "web page: the platform page is made on first need and given what was asked before" {
    TestBackend.reset();
    WebPage.setBackend(&TestBackend.backend);
    defer WebPage.setBackend(null);
    var page = WebPage.init(std.testing.allocator);
    try page.addBridge("clipboard");
    try page.addBridge("clipboard");
    try page.load("https://example.com/");
    try std.testing.expectEqualStrings("", TestBackend.record());
    try std.testing.expect(page.nativeView() != null);
    page.goBack();
    page.goForward();
    page.reload();
    page.deinit();
    try std.testing.expectEqualStrings("create clipboard trust: https://example.com/ https://example.com/ back forward reload destroy ", TestBackend.record());
}

test "web page: the media volume is clamped, kept, given to a page made later, and only where supported" {
    TestBackend.reset();
    WebPage.setBackend(null);
    try std.testing.expect(!WebPage.mediaVolumeSupported());
    WebPage.setBackend(&TestBackend.backend);
    try std.testing.expect(!WebPage.mediaVolumeSupported());
    WebPage.setBackend(&TestBackend.volume_backend);
    defer WebPage.setBackend(null);
    try std.testing.expect(WebPage.mediaVolumeSupported());

    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    page.setMediaVolume(1.5);
    try std.testing.expectEqual(@as(f32, 1), page.mediaVolume());
    page.setMediaVolume(0.4);
    // No platform page yet: kept, then given to the one made.
    try std.testing.expect(TestBackend.media_volume == null);
    try std.testing.expect(page.nativeView() != null);
    try std.testing.expectEqual(@as(?f32, 0.4), TestBackend.media_volume);
    page.setMediaVolume(-1);
    try std.testing.expectEqual(@as(?f32, 0), TestBackend.media_volume);

    // A full volume is the platform's own: a page made at 1 is told nothing.
    TestBackend.reset();
    var full = WebPage.init(std.testing.allocator);
    defer full.deinit();
    try std.testing.expect(full.nativeView() != null);
    try std.testing.expect(TestBackend.media_volume == null);
}

test "web page: a report is kept and heard, a message is heard, a bad address fails" {
    TestBackend.reset();
    WebPage.setBackend(&TestBackend.backend);
    defer WebPage.setBackend(null);
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    var listener: TestListener = .{};
    page.onChange(views.Callback.init(TestListener, &listener, TestListener.changed));
    page.onMessage(WebPageMessageCallback.init(TestListener, &listener, TestListener.heard));
    _ = page.nativeView();

    TestBackend.page.?.update(.{ .url = "https://example.com/a", .title = "A", .can_go_back = true });
    try std.testing.expectEqualStrings("https://example.com/a", page.url());
    try std.testing.expectEqualStrings("A", page.title());
    try std.testing.expect(page.canGoBack() and !page.canGoForward());
    try std.testing.expectEqual(@as(u32, 1), listener.changes);

    TestBackend.page.?.receive(.{ .bridge = "clipboard", .body = "copied" });
    try std.testing.expectEqualStrings("copied", listener.body[0..listener.body_length]);

    // An address the platform cannot parse fails, and is a change.
    try page.load("not an address");
    try std.testing.expectEqualStrings("Not an address: not an address", page.failure());
    try std.testing.expectEqual(@as(u32, 2), listener.changes);
    // An accepted address clears it.
    try page.load("https://example.com/b");
    try std.testing.expectEqualStrings("", page.failure());
}

test "web page: the bridges hear the first address asked for, not one asked for later" {
    TestBackend.reset();
    WebPage.setBackend(&TestBackend.backend);
    defer WebPage.setBackend(null);
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    try page.load("https://own.example/");
    try page.load("https://elsewhere.example/");
    _ = page.nativeView();
    // Trusted: the app's own page; loaded: the one asked for last.
    try std.testing.expectEqualStrings("create trust: https://own.example/ https://elsewhere.example/ ", TestBackend.record());
}

test "web page: a refused address is reported, read from the page's own copy, and kept until one is accepted" {
    TestBackend.reset();
    WebPage.setBackend(&TestBackend.backend);
    defer WebPage.setBackend(null);
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    // Asked for before the platform page exists: refused as it is made.
    try page.load("bad address");
    _ = page.nativeView();
    try std.testing.expectEqualStrings("Not an address: bad address", page.failure());
    // A retry with the page's own address, whose old bytes the load frees.
    try page.load(page.url());
    try std.testing.expectEqualStrings("Not an address: bad address", page.failure());
    // An unrelated report keeps it; an accepted address clears it.
    TestBackend.page.?.update(.{ .title = "Still here" });
    try std.testing.expectEqualStrings("Not an address: bad address", page.failure());
    try page.load("https://example.com/");
    try std.testing.expectEqualStrings("", page.failure());
}

test "web page: a platform that will not make a page is asked once, and says so" {
    TestBackend.reset();
    TestBackend.refuse_create = true;
    WebPage.setBackend(&TestBackend.backend);
    defer WebPage.setBackend(null);
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    try std.testing.expect(page.nativeView() == null);
    try std.testing.expect(page.nativeView() == null);
    try std.testing.expectEqualStrings("create ", TestBackend.record());
    try std.testing.expectEqualStrings("The web view could not be made.", page.failure());
}

test "web page: a request for a new window goes to its handler, else loads here" {
    TestBackend.reset();
    WebPage.setBackend(&TestBackend.backend);
    defer WebPage.setBackend(null);
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    try page.load("https://example.com/");
    _ = page.nativeView();
    // No handler: it loads in this page.
    page.requestOpen("https://example.org/");
    try std.testing.expectEqualStrings("https://example.org/", page.url());

    const Opened = struct {
        const Self = @This();

        /// The address the page asked to open.
        address: [64]u8 = undefined,
        /// How much of `address` holds it.
        length: usize = 0,

        /// Keeps the address.
        ///
        /// - `self`: the record.
        /// - `url`: the address.
        fn keep(self: *Self, url: []const u8) void {
            @memcpy(self.address[0..url.len], url);
            self.length = url.len;
        }
    };
    var opened: Opened = .{};
    page.onOpenRequest(mod.WebPageOpenCallback.init(Opened, &opened, Opened.keep));
    page.requestOpen("https://example.net/");
    try std.testing.expectEqualStrings("https://example.net/", opened.address[0..opened.length]);
    // Handed off, not loaded here.
    try std.testing.expectEqualStrings("https://example.org/", page.url());
}

test "web page: requests to open, and messages, are sent to their publishers; a listener keeps an address from loading here" {
    const rx = events.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    TestBackend.reset();
    WebPage.setBackend(&TestBackend.backend);
    defer WebPage.setBackend(null);
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    try page.load("https://example.com/");
    _ = page.nativeView();
    const Heard = struct {
        const Self = @This();

        /// How many addresses were heard.
        addresses: usize = 0,
        /// How many messages were heard.
        messages: usize = 0,

        /// Counts an address.
        ///
        /// - `self`: the record.
        /// - `address`: the address.
        pub fn call(self: *Self, address: []const u8) void {
            _ = address;
            self.addresses += 1;
        }
    };
    const Messages = struct {
        const Self = @This();

        /// The record the messages count into.
        heard: *Heard,

        /// Counts a message.
        ///
        /// - `self`: the counter.
        /// - `message`: the message.
        pub fn call(self: *const Self, message: WebPageMessage) void {
            _ = message;
            self.heard.messages += 1;
        }
    };
    var heard: Heard = .{};
    var requests = try (try page.openRequestsPublisher()).forEach(&heard);
    defer requests.release();
    var messages = try (try page.messagesPublisher()).forEach(Messages{ .heard = &heard });
    defer messages.release();
    page.requestOpen("https://example.org/");
    try std.testing.expectEqual(@as(usize, 1), heard.addresses);
    // Someone listened: not loaded here.
    try std.testing.expectEqualStrings("https://example.com/", page.url());
    page.receive(.{ .bridge = "app", .body = "hello" });
    try std.testing.expectEqual(@as(usize, 1), heard.messages);
}

test "web page: inspectable is kept and given to a page made later" {
    TestBackend.reset();
    WebPage.setBackend(&TestBackend.backend);
    defer WebPage.setBackend(null);
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    page.setInspectable(true);
    try std.testing.expect(page.inspectable);
    // The test backend has no developer tools: made all the same, nothing applied.
    try std.testing.expect(page.nativeView() != null);
}

test "web page: ephemeral is chosen before the platform page is made, not after" {
    TestBackend.reset();
    WebPage.setBackend(&TestBackend.backend);
    defer WebPage.setBackend(null);
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    page.setEphemeral(true);
    try std.testing.expect(page.ephemeral);
    try std.testing.expect(page.nativeView() != null);
    // Made: the store cannot change, so the choice stands.
    page.setEphemeral(false);
    try std.testing.expect(page.ephemeral);
}

test "web page: the application name is chosen before the platform page is made, not after" {
    TestBackend.reset();
    WebPage.setBackend(&TestBackend.backend);
    defer WebPage.setBackend(null);
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    try page.setApplicationName("Version/1.0 Example/1.0");
    try page.setApplicationName("Version/27.2 Safari/605.1.15");
    try std.testing.expectEqualStrings("Version/27.2 Safari/605.1.15", page.application_name.?);
    try page.setApplicationName("");
    try std.testing.expect(page.application_name == null);
    try page.setApplicationName("Version/27.2 Safari/605.1.15");
    try std.testing.expect(page.nativeView() != null);
    // Made: the user agent cannot change, so the name stands.
    try page.setApplicationName("Other/1.0");
    try std.testing.expectEqualStrings("Version/27.2 Safari/605.1.15", page.application_name.?);
}

test "web page: developer tools are kept, and the inspector shows only while they are on" {
    TestBackend.reset();
    WebPage.setBackend(&TestBackend.backend);
    defer WebPage.setBackend(null);
    // The test backend has none to offer.
    try std.testing.expect(!WebPage.developerToolsSupported());
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    page.showInspector();
    page.setDeveloperTools(true);
    try std.testing.expect(page.developer_tools);
    try std.testing.expect(page.nativeView() != null);
    page.showInspector();
}

test "web page: a script runs wrapped to return JSON, only once the page is shown and where scripts run" {
    TestBackend.reset();
    var listener: TestListener = .{};
    const callback = mod.WebPageScriptCallback.init(TestListener, &listener, TestListener.ran);

    // A backend that runs none: refused at once, even once shown.
    WebPage.setBackend(&TestBackend.backend);
    try std.testing.expect(!WebPage.scriptsSupported());
    var plain = WebPage.init(std.testing.allocator);
    defer plain.deinit();
    _ = plain.nativeView();
    try plain.evaluate("return 1;", callback);
    try std.testing.expect(listener.answer_failed);
    try std.testing.expectEqualStrings("Scripts cannot run on this platform.", listener.answer[0..listener.answer_length]);

    WebPage.setBackend(&TestBackend.script_backend);
    defer WebPage.setBackend(null);
    try std.testing.expect(WebPage.scriptsSupported());
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    // Not shown yet: no platform page to run it in.
    try page.evaluate("return 1;", callback);
    try std.testing.expectEqualStrings("The page has not been shown yet.", listener.answer[0..listener.answer_length]);

    _ = page.nativeView();
    try page.evaluate("return document.title;", callback);
    try std.testing.expect(!listener.answer_failed);
    try std.testing.expectEqualStrings("\"ran\"", listener.answer[0..listener.answer_length]);
    const ran = TestBackend.script[0..TestBackend.script_length];
    try std.testing.expect(std.mem.find(u8, ran, "return document.title;") != null);
    try std.testing.expect(std.mem.endsWith(u8, ran, "return JSON.stringify(zigguiValue === undefined ? null : zigguiValue);"));
}

test "web page: a snapshot is asked of the platform page with its width, only once shown and where supported" {
    TestBackend.reset();
    var listener: TestListener = .{};
    const callback = mod.WebPageSnapshotCallback.init(TestListener, &listener, TestListener.pictured);

    WebPage.setBackend(&TestBackend.backend);
    try std.testing.expect(!WebPage.snapshotsSupported());
    WebPage.setBackend(&TestBackend.script_backend);
    defer WebPage.setBackend(null);
    try std.testing.expect(WebPage.snapshotsSupported());
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    page.snapshot(800, callback);
    try std.testing.expect(listener.answer_failed);
    _ = page.nativeView();
    page.snapshot(800, callback);
    try std.testing.expect(!listener.answer_failed);
    try std.testing.expectEqualStrings("\x89PNG", listener.answer[0..listener.answer_length]);
    try std.testing.expectEqual(@as(u32, 800), TestBackend.snapshot_width);
}

test "web page: loading follows the platform's report" {
    TestBackend.reset();
    WebPage.setBackend(&TestBackend.backend);
    defer WebPage.setBackend(null);
    var page = WebPage.init(std.testing.allocator);
    defer page.deinit();
    _ = page.nativeView();
    try std.testing.expect(!page.isLoading());
    TestBackend.page.?.update(.{ .url = "https://example.com/", .loading = true });
    try std.testing.expect(page.isLoading());
    TestBackend.page.?.update(.{ .url = "https://example.com/" });
    try std.testing.expect(!page.isLoading());
}
