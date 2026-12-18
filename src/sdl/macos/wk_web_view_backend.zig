//! The macOS `WebPageBackend`: a `WKWebView` per `WebPage`, placed by the
//! native-view host (`AppKitNativeHost`) where its `WebView` is. Pages post
//! to bridges through `WKScriptMessageHandler`s, heard only from the main
//! frame of the first origin the page loaded; key-value observing reports
//! the address, title and history, and a navigation delegate the failures.
//! macOS only; nothing here is analyzed on other targets, as `WebBackend`
//! reaches it only behind `os_tag == .macos`. Ported from zigwebview.
//!
//! The media volume (`WebPage.setMediaVolume`) is WebKit's INTERNAL API:
//! `WKPageSetMediaVolume(WKPageRef, float)` on the page `WKWebView`'s
//! `_pageRefForTransitionToWKWebView` returns. It is unsupported, may change
//! or vanish in any macOS release, and gets an app rejected from the Mac App
//! Store, so it is compiled in only when the app opts in
//! (`AppOptions.webkit_private_api`); off, neither the call nor the symbol's
//! name is in the binary. On, both are looked up at run time and skipped
//! (logged once) when missing, never sent blind. The same option gates the
//! other INTERNAL API used here: the context menu's Download Linked File
//! (`_webView:contextMenuDidCreateDownload:`) and the in-app developer tools
//! (`_setDeveloperExtrasEnabled:`, `_inspector`).
//!
//! An app's scripts (`WebPage.evaluate`) run through the public
//! `callAsyncJavaScript:arguments:inFrame:inContentWorld:completionHandler:`
//! (macOS 11) in the content world `ZigguiScripts`, apart from the page's own
//! scripts; snapshots (`WebPage.snapshot`) through
//! `takeSnapshotWithConfiguration:completionHandler:`, encoded as PNG. Each
//! completion handler reaches its callback through a small heap record
//! (`PendingCall`), kept on its page's list until answered: destroying the
//! page answers what is still waiting at once ("The page was closed."), so
//! no caller waits on a page that is gone, and WebKit's own late answer is
//! then dropped, only freeing the record.

const std = @import("std");
const log = std.log.scoped(.ziggui_wk_web_view_backend);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const views = @import("views");

/// `NSURLErrorCancelled`: a load the user or a newer load stopped, not a failure.
const url_error_cancelled: i64 = -999;

/// One `WebPage`'s WebKit objects (each owned, +1) and what it reports; a
/// node of the list of live pages.
const NativePage = struct {
    const Self = @This();

    /// The page it reports to.
    page: *views.WebPage,
    /// The `WKWebView`.
    view: mod.Id,
    /// Its content controller, where the bridges are registered.
    controller: mod.Id,
    /// The handler every bridge of this page is registered with.
    handler: mod.Id,
    /// The key-value observer of the view's address, title and history.
    observer: mod.Id,
    /// The navigation delegate (the view holds it weakly).
    navigation: mod.Id,
    /// The UI delegate, which hears a request for a new window (the view holds it weakly).
    ui: mod.Id,
    /// The origin the bridges hear (`WebPage` tells it: the first address
    /// the app asked for), or nil before it is told, when they hear none.
    trusted_url: mod.Id = null,
    /// Why the last load failed, until a load commits.
    failure: [512]u8 = undefined,
    /// How many bytes of `failure` are used.
    failure_length: usize = 0,
    /// The next live page.
    next: ?*Self = null,
    /// The previous live page.
    previous: ?*Self = null,
    /// The scripts and snapshots asked of the page and not yet answered.
    pending: ?*PendingCall = null,

    /// Tells the page what it shows now: its address, title, history and
    /// failure. Called from WebKit's notifications only, inside the run
    /// loop's autorelease pool, which holds the strings it reads (a pool of
    /// its own would drain before the notification returns, and with it what
    /// a page destroyed in `onChange` handed over: see `destroy`).
    ///
    /// - `self`: the page.
    fn report(self: *Self) void {
        WkWebViewBackend.delivering += 1;
        defer WkWebViewBackend.delivering -= 1;
        const address = mod.ObjectiveC.send(mod.Id, self.view, "URL", .{});
        self.page.update(.{
            .url = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, address, "absoluteString", .{})),
            .title = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, self.view, "title", .{})),
            .failure = self.failure[0..self.failure_length],
            .can_go_back = mod.ObjectiveC.send(u8, self.view, "canGoBack", .{}) != 0,
            .can_go_forward = mod.ObjectiveC.send(u8, self.view, "canGoForward", .{}) != 0,
            .loading = mod.ObjectiveC.send(u8, self.view, "isLoading", .{}) != 0,
        });
    }
};

/// A script or snapshot waiting on WebKit's completion handler, on its
/// page's list while the page lives: what to call with the outcome.
const PendingCall = struct {
    const Self = @This();

    /// The page it was asked of; null once that page was destroyed, the call answered then.
    native: ?*NativePage,
    /// Called once with a script's result; null for a snapshot.
    script: ?views.WebPageScriptCallback = null,
    /// Called once with a snapshot; null for a script.
    snapshot: ?views.WebPageSnapshotCallback = null,
    /// The page's next pending call.
    next: ?*Self = null,
    /// The page's previous pending call.
    previous: ?*Self = null,

    /// What a call still waiting hears when its page is destroyed.
    const closed: []const u8 = "The page was closed.";

    /// A call put on `native`'s list; the completion handler frees it.
    ///
    /// - `native`: the page asked.
    /// - `script`: the script's callback, or null.
    /// - `snapshot`: the snapshot's callback, or null.
    /// - Returns: the call, or null when it cannot be made.
    fn create(native: *NativePage, script: ?views.WebPageScriptCallback, snapshot: ?views.WebPageSnapshotCallback) ?*Self {
        const self = std.heap.c_allocator.create(Self) catch return null;
        self.* = .{ .native = native, .script = script, .snapshot = snapshot, .next = native.pending };
        if (native.pending) |head| head.previous = self;
        native.pending = self;
        return self;
    }

    /// Takes the call off its page's list, as its completion handler answers it.
    ///
    /// - `self`: the call; its page still lives.
    fn unlink(self: *Self) void {
        const native = self.native orelse return;
        if (self.previous) |previous| previous.next = self.next else native.pending = self.next;
        if (self.next) |next| next.previous = self.previous;
        self.native = null;
        self.next = null;
        self.previous = null;
    }

    /// Answers the call with `closed`, its page going; the record stays for WebKit's handler to free.
    ///
    /// - `self`: the call, already off its page's list.
    fn answerClosed(self: *Self) void {
        if (self.script) |callback| callback.call(.{ .failure = closed });
        if (self.snapshot) |callback| callback.call(.{ .failure = closed });
    }
};

/// The WebKit web view behind every `WebPage` on macOS.
pub const WkWebViewBackend = struct {
    const Self = @This();

    /// The backend `WebPage`s are made with.
    pub const backend: views.WebPageBackend = .{
        .create = Self.create,
        .destroy = Self.destroy,
        .view = Self.view,
        .trust = Self.trust,
        .load = Self.load,
        .go_back = Self.goBack,
        .go_forward = Self.goForward,
        .reload = Self.reload,
        .add_bridge = Self.addBridge,
        .set_media_volume = if (sdl.has_webkit_private_api) Self.setMediaVolume else null,
        .set_inspectable = Self.setInspectable,
        .set_developer_tools = if (sdl.has_webkit_private_api) Self.setDeveloperTools else null,
        .show_inspector = if (sdl.has_webkit_private_api) Self.showInspector else null,
        .evaluate_script = Self.evaluateScript,
        .take_snapshot = Self.takeSnapshot,
    };

    /// The navigation delegate's methods: failures and commits, and what
    /// turns a navigation into a download. The context menu's Download Linked
    /// File reaches an app only through WebKit's INTERNAL
    /// `_webView:contextMenuDidCreateDownload:`, so that one is built in only
    /// with `AppOptions.webkit_private_api` (never for the Mac App Store).
    const navigation_methods = [_]mod.ObjectiveCMethod{
        .{ .selector = "webView:didFailNavigation:withError:", .implementation = @ptrCast(&Self.onFail), .types = "v@:@@@" },
        .{ .selector = "webView:didFailProvisionalNavigation:withError:", .implementation = @ptrCast(&Self.onFail), .types = "v@:@@@" },
        .{ .selector = "webView:didCommitNavigation:", .implementation = @ptrCast(&Self.onCommit), .types = "v@:@@" },
        .{ .selector = "webView:decidePolicyForNavigationAction:decisionHandler:", .implementation = @ptrCast(&Self.onDecideAction), .types = "v@:@@@?" },
        .{ .selector = "webView:decidePolicyForNavigationResponse:decisionHandler:", .implementation = @ptrCast(&Self.onDecideResponse), .types = "v@:@@@?" },
        .{ .selector = "webView:navigationAction:didBecomeDownload:", .implementation = @ptrCast(&Self.onBecameDownload), .types = "v@:@@@" },
        .{ .selector = "webView:navigationResponse:didBecomeDownload:", .implementation = @ptrCast(&Self.onBecameDownload), .types = "v@:@@@" },
    } ++ (if (sdl.has_webkit_private_api) [_]mod.ObjectiveCMethod{
        .{ .selector = "_webView:contextMenuDidCreateDownload:", .implementation = @ptrCast(&Self.onContextMenuDownload), .types = "v@:@@" },
    } else [_]mod.ObjectiveCMethod{});

    /// `WKNavigationActionPolicyAllow` and `WKNavigationResponsePolicyAllow`.
    const policy_allow: i64 = 1;

    /// `WKNavigationActionPolicyDownload` and `WKNavigationResponsePolicyDownload` (macOS 11.3).
    const policy_download: i64 = 2;

    /// A navigation decision handler, taking the policy.
    const DecisionInvoke = fn (*anyopaque, i64) callconv(.c) void;

    /// The view properties key-value observing reports.
    const watched_key_paths = [_][*:0]const u8{ "URL", "title", "canGoBack", "canGoForward", "loading" };

    /// The content world an app's scripts run in, apart from the page's.
    const script_world_name = "ZigguiScripts";

    /// `NSBitmapImageFileTypePNG`.
    const bitmap_file_type_png: u64 = 4;

    /// The `NSError` user-info key WebKit puts a script exception's message under.
    const exception_message_key = "WKJavaScriptExceptionMessage";

    // Inside the struct, as Cocoa's are, so a file-level `refAllDecls` on
    // another OS never asks the linker for them.

    /// The first live page, or null.
    var first: ?*NativePage = null;

    /// How many WebKit notifications are being delivered to the app now
    /// (nested): a page destroyed from inside one (an `onChange` or
    /// `onMessage` that frees it) has its WebKit objects autoreleased, not
    /// released, so they outlive the notification WebKit is still in.
    var delivering: u32 = 0;

    /// Whether the missing private media-volume API was logged already.
    var media_volume_missing_logged: bool = false;

    /// The website data store ephemeral pages share, retained; null until one is made.
    var ephemeral_store: mod.Id = null;

    /// Makes a `WKWebView` with nothing loaded, its observer, navigation
    /// delegate and bridge handler.
    ///
    /// - `page`: the page it reports to.
    /// - Returns: the handle, or null when WebKit will not vend what it needs.
    fn create(page: *views.WebPage) ?*anyopaque {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        const configuration = mod.ObjectiveC.new("WKWebViewConfiguration");
        if (configuration == null) return null;
        // The view keeps a copy of its own.
        defer mod.ObjectiveC.release(configuration);
        // A private page's cookies, caches and storage live in memory only, in
        // one store every private page shares, gone at quit.
        if (page.ephemeral) {
            const store = Self.ephemeralStore();
            if (store == null) return null;
            mod.ObjectiveC.send(void, configuration, "setWebsiteDataStore:", .{store});
        }
        // WebKit's user agent ends at its engine tokens; the app's product
        // and version follow them (public API, macOS 10.11).
        if (page.application_name) |name| {
            mod.ObjectiveC.send(void, configuration, "setApplicationNameForUserAgent:", .{mod.ObjectiveC.string(name.ptr)});
        }
        // Pages may go full screen (the Fullscreen API: a video player's full
        // screen button), which `WKWebView` leaves off; public since macOS 12.3.
        const preferences = mod.ObjectiveC.send(mod.Id, configuration, "preferences", .{});
        if (preferences != null and mod.ObjectiveC.send(u8, preferences, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed("setElementFullscreenEnabled:")}) != 0) {
            mod.ObjectiveC.send(void, preferences, "setElementFullscreenEnabled:", .{@as(u8, 1)});
        }
        const controller = mod.ObjectiveC.retain(mod.ObjectiveC.send(mod.Id, configuration, "userContentController", .{}));
        // The host sets the real frame on its first frame.
        const web_view = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("WKWebView"), "alloc", .{}), "initWithFrame:configuration:", .{ mod.CGRect{}, configuration });
        const handler = Self.instance("ZigguiWebBridge", &.{.{ .selector = "userContentController:didReceiveScriptMessage:", .implementation = @ptrCast(&Self.onMessage), .types = "v@:@@" }});
        const observer = Self.instance("ZigguiWebObserver", &.{.{ .selector = "observeValueForKeyPath:ofObject:change:context:", .implementation = @ptrCast(&Self.onObserve), .types = "v@:@@@^v" }});
        const navigation = Self.instance("ZigguiWebNavigation", &navigation_methods);
        const ui = Self.instance("ZigguiWebUI", &.{.{ .selector = "webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:", .implementation = @ptrCast(&Self.onCreateWebView), .types = "@@:@@@@" }});
        const native = std.heap.c_allocator.create(NativePage) catch |err| blk: {
            log.warn("page not made: {s}", .{@errorName(err)});
            break :blk null;
        };
        if (controller == null or web_view == null or handler == null or observer == null or navigation == null or ui == null or native == null) {
            for ([_]mod.Id{ controller, web_view, handler, observer, navigation, ui }) |object| mod.ObjectiveC.release(object);
            if (native) |unused| std.heap.c_allocator.destroy(unused);
            return null;
        }
        native.?.* = .{ .page = page, .view = web_view, .controller = controller, .handler = handler, .observer = observer, .navigation = navigation, .ui = ui, .next = first };
        mod.ObjectiveC.send(void, web_view, "setNavigationDelegate:", .{navigation});
        mod.ObjectiveC.send(void, web_view, "setUIDelegate:", .{ui});
        mod.ObjectiveC.send(void, web_view, "setAllowsBackForwardNavigationGestures:", .{@as(u8, 1)});
        for (watched_key_paths) |key_path| {
            mod.ObjectiveC.send(void, web_view, "addObserver:forKeyPath:options:context:", .{ observer, mod.ObjectiveC.string(key_path), @as(u64, 0), @as(?*anyopaque, null) });
        }
        if (first) |head| head.previous = native.?;
        first = native.?;
        return native.?;
    }

    /// Takes the view out of the window and frees every object of the page.
    ///
    /// - `handle`: the page.
    fn destroy(handle: *anyopaque) void {
        const native = Self.nativeOf(handle);
        Self.detach(native);
        Self.answerPending(native);
        mod.WkDownloadDelegate.forget(native.page);
        // Inside a WebKit notification (the app freed the page from a
        // callback), WebKit is still using these: the run loop's pool frees
        // them once it returns. Outside one, at once (there may be no pool).
        const free = if (delivering > 0) &mod.ObjectiveC.autorelease else &mod.ObjectiveC.release;
        for ([_]mod.Id{ native.view, native.controller, native.handler, native.observer, native.navigation, native.ui, native.trusted_url }) |object| free(object);
        if (native.previous) |previous| previous.next = native.next else first = native.next;
        if (native.next) |next| next.previous = native.previous;
        std.heap.c_allocator.destroy(native);
    }

    /// Stops a page and takes it out of everything that reaches it: its
    /// observer, delegate and bridges, its load, and the window.
    ///
    /// - `native`: the page.
    fn detach(native: *NativePage) void {
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        // Key-value observing throws if the view goes while still observed.
        for (watched_key_paths) |key_path| {
            mod.ObjectiveC.send(void, native.view, "removeObserver:forKeyPath:context:", .{ native.observer, mod.ObjectiveC.string(key_path), @as(?*anyopaque, null) });
        }
        mod.ObjectiveC.send(void, native.view, "setNavigationDelegate:", .{@as(mod.Id, null)});
        mod.ObjectiveC.send(void, native.view, "setUIDelegate:", .{@as(mod.Id, null)});
        mod.ObjectiveC.send(void, native.controller, "removeAllScriptMessageHandlers", .{});
        // Stopped and blanked now: the native-view host keeps the view until
        // its next frame drops it, and a page left running would keep
        // loading, and playing its sound, until then.
        mod.ObjectiveC.send(void, native.view, "stopLoading", .{});
        _ = mod.ObjectiveC.send(mod.Id, native.view, "loadHTMLString:baseURL:", .{ mod.ObjectiveC.string(""), @as(mod.Id, null) });
        // The native-view host drops a view taken out of its container.
        mod.ObjectiveC.send(void, native.view, "removeFromSuperview", .{});
    }

    /// The `WKWebView`, for the native-view host to place.
    ///
    /// - `handle`: the page.
    /// - Returns: the view.
    fn view(handle: *anyopaque) ?*anyopaque {
        return Self.nativeOf(handle).view;
    }

    /// Sets the origin the bridges hear; an address `NSURL` will not parse
    /// leaves them hearing none.
    ///
    /// - `handle`: the page.
    /// - `url`: the trusted address.
    fn trust(handle: *anyopaque, url: [:0]const u8) void {
        const native = Self.nativeOf(handle);
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        const address = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSURL"), "URLWithString:", .{mod.ObjectiveC.string(url.ptr)});
        mod.ObjectiveC.release(native.trusted_url);
        native.trusted_url = mod.ObjectiveC.retain(address);
    }

    /// Loads `url`: a `file:` URL with read access to its folder (WebKit will
    /// not read a file through a request), anything else through a request.
    ///
    /// - `handle`: the page.
    /// - `url`: the address.
    /// - Returns: false when `NSURL` will not parse it.
    fn load(handle: *anyopaque, url: [:0]const u8) bool {
        const native = Self.nativeOf(handle);
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        const address = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSURL"), "URLWithString:", .{mod.ObjectiveC.string(url.ptr)});
        if (address == null) return false;
        if (mod.ObjectiveC.send(u8, address, "isFileURL", .{}) != 0) {
            const folder = mod.ObjectiveC.send(mod.Id, address, "URLByDeletingLastPathComponent", .{});
            _ = mod.ObjectiveC.send(mod.Id, native.view, "loadFileURL:allowingReadAccessToURL:", .{ address, folder });
            return true;
        }
        const request = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSURLRequest"), "requestWithURL:", .{address});
        _ = mod.ObjectiveC.send(mod.Id, native.view, "loadRequest:", .{request});
        return true;
    }

    /// Goes back one page, if the history has one.
    ///
    /// - `handle`: the page.
    fn goBack(handle: *anyopaque) void {
        _ = mod.ObjectiveC.send(mod.Id, Self.nativeOf(handle).view, "goBack", .{});
    }

    /// Goes forward one page, if the history has one.
    ///
    /// - `handle`: the page.
    fn goForward(handle: *anyopaque) void {
        _ = mod.ObjectiveC.send(mod.Id, Self.nativeOf(handle).view, "goForward", .{});
    }

    /// Loads the page showing again.
    ///
    /// - `handle`: the page.
    fn reload(handle: *anyopaque) void {
        _ = mod.ObjectiveC.send(mod.Id, Self.nativeOf(handle).view, "reload", .{});
    }

    /// Lets the page post messages under `name`.
    ///
    /// - `handle`: the page.
    /// - `name`: the bridge's name.
    fn addBridge(handle: *anyopaque, name: [:0]const u8) void {
        const native = Self.nativeOf(handle);
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        // WebKit throws on a name already taken, and an exception thrown through
        // Zig frames aborts the process; removing an unknown name does nothing.
        const key = mod.ObjectiveC.string(name.ptr);
        mod.ObjectiveC.send(void, native.controller, "removeScriptMessageHandlerForName:", .{key});
        mod.ObjectiveC.send(void, native.controller, "addScriptMessageHandler:name:", .{ native.handler, key });
    }

    /// The website data store every ephemeral page shares, which keeps nothing on disk.
    ///
    /// - Returns: the store, or null when WebKit will not make one (the page is then not made, rather than made persistent).
    fn ephemeralStore() mod.Id {
        // WebKit's non-persistent store, made on first need and kept for the process.
        if (ephemeral_store == null) {
            ephemeral_store = mod.ObjectiveC.retain(mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("WKWebsiteDataStore"), "nonPersistentDataStore", .{}));
        }
        return ephemeral_store;
    }

    /// Lets Safari's Web Inspector attach to the page (`isInspectable`, macOS
    /// 13.3); nothing on an older WebKit.
    ///
    /// - `handle`: the page.
    /// - `inspectable`: whether it may.
    fn setInspectable(handle: *anyopaque, inspectable: bool) void {
        const web_view = Self.nativeOf(handle).view;
        if (mod.ObjectiveC.send(u8, web_view, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed("setInspectable:")}) == 0) return;
        mod.ObjectiveC.send(void, web_view, "setInspectable:", .{@as(u8, @intFromBool(inspectable))});
    }

    /// Turns the page's developer tools on or off through WebKit's INTERNAL
    /// `developerExtrasEnabled` preference (only built in with
    /// `AppOptions.webkit_private_api`; never for the Mac App Store). Off, an
    /// open inspector closes.
    ///
    /// - `handle`: the page.
    /// - `enabled`: whether they are on.
    fn setDeveloperTools(handle: *anyopaque, enabled: bool) void {
        const web_view = Self.nativeOf(handle).view;
        // The view's configuration is a copy, but it shares the view's live preferences.
        const configuration = mod.ObjectiveC.send(mod.Id, web_view, "configuration", .{});
        const preferences = mod.ObjectiveC.send(mod.Id, configuration, "preferences", .{});
        if (preferences == null or mod.ObjectiveC.send(u8, preferences, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed("_setDeveloperExtrasEnabled:")}) == 0) {
            return log.warn("WebKit's internal developer tools are missing on this macOS", .{});
        }
        if (!enabled) if (Self.inspectorOf(web_view)) |inspector| mod.ObjectiveC.send(void, inspector, "close", .{});
        mod.ObjectiveC.send(void, preferences, "_setDeveloperExtrasEnabled:", .{@as(u8, @intFromBool(enabled))});
    }

    /// Shows the page's Web Inspector in a window of its own, through WebKit's
    /// INTERNAL `_inspector` (only built in with `AppOptions.webkit_private_api`).
    ///
    /// - `handle`: the page.
    fn showInspector(handle: *anyopaque) void {
        const web_view = Self.nativeOf(handle).view;
        const inspector = Self.inspectorOf(web_view) orelse return log.warn("WebKit's internal Web Inspector is missing on this macOS", .{});
        mod.ObjectiveC.send(void, inspector, "show", .{});
        // Detached, never docked: docked, WebKit would share the view's
        // superview with it and resize the view, which the native host places each frame.
        if (mod.ObjectiveC.send(u8, inspector, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed("detach")}) != 0) mod.ObjectiveC.send(void, inspector, "detach", .{});
    }

    /// Runs `script` as an async function body in the main frame, in the
    /// `ZigguiScripts` content world; `onScriptDone` hands back its result.
    ///
    /// - `handle`: the page.
    /// - `script`: the function body.
    /// - `callback`: called once with the result.
    fn evaluateScript(handle: *anyopaque, script: [:0]const u8, callback: views.WebPageScriptCallback) void {
        const native = Self.nativeOf(handle);
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        const selector = "callAsyncJavaScript:arguments:inFrame:inContentWorld:completionHandler:";
        const world_class = mod.ObjectiveC.class("WKContentWorld");
        if (world_class == null or mod.ObjectiveC.send(u8, native.view, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed(selector)}) == 0) {
            return callback.call(.{ .failure = "This macOS cannot run an app's scripts." });
        }
        const world = mod.ObjectiveC.send(mod.Id, world_class, "worldWithName:", .{mod.ObjectiveC.string(script_world_name)});
        const source = mod.ObjectiveC.string(script.ptr);
        if (world == null or source == null) return callback.call(.{ .failure = "The script could not be handed to WebKit." });
        const pending = PendingCall.create(native, callback, null) orelse return callback.call(.{ .failure = "Out of memory." });
        // `void (^)(id result, NSError *error)`.
        var block = mod.ObjectiveCBlock(fn (*anyopaque, mod.Id, mod.Id) callconv(.c) void).init(&Self.onScriptDone, pending);
        // Five arguments, past `send`: no arguments, the main frame (nil), the world, the handler.
        mod.ObjectiveC.messenger(fn (mod.Id, mod.Id, mod.Id, mod.Id, mod.Id, mod.Id, *anyopaque) callconv(.c) void)(native.view, mod.ObjectiveC.selectorNamed(selector), source, null, null, world, @ptrCast(&block));
    }

    /// Pictures the view as it shows, scaled down to `max_width` pixels when
    /// wider; `onSnapshotDone` hands back the PNG.
    ///
    /// - `handle`: the page.
    /// - `max_width`: the widest picture wanted, in pixels; 0 for no limit.
    /// - `callback`: called once with the picture.
    fn takeSnapshot(handle: *anyopaque, max_width: u32, callback: views.WebPageSnapshotCallback) void {
        const native = Self.nativeOf(handle);
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        const configuration = mod.ObjectiveC.new("WKSnapshotConfiguration");
        if (configuration == null) return callback.call(.{ .failure = "This macOS cannot picture a page." });
        defer mod.ObjectiveC.release(configuration);
        if (max_width > 0) {
            // `snapshotWidth` is in points; the picture is that times the screen's scale.
            const window = mod.ObjectiveC.send(mod.Id, native.view, "window", .{});
            const scale: f64 = if (window != null) mod.ObjectiveC.send(f64, window, "backingScaleFactor", .{}) else 2;
            const widest = @as(f64, @floatFromInt(max_width)) / @max(scale, 1);
            const bounds = mod.ObjectiveC.send(mod.CGRect, native.view, "bounds", .{});
            if (bounds.size.width > widest) {
                const width = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSNumber"), "numberWithDouble:", .{widest});
                mod.ObjectiveC.send(void, configuration, "setSnapshotWidth:", .{width});
            }
        }
        const pending = PendingCall.create(native, null, callback) orelse return callback.call(.{ .failure = "Out of memory." });
        // `void (^)(NSImage *image, NSError *error)`.
        var block = mod.ObjectiveCBlock(fn (*anyopaque, mod.Id, mod.Id) callconv(.c) void).init(&Self.onSnapshotDone, pending);
        mod.ObjectiveC.send(void, native.view, "takeSnapshotWithConfiguration:completionHandler:", .{ configuration, @as(*anyopaque, @ptrCast(&block)) });
    }

    /// The completion handler of `evaluateScript`: the string the script
    /// returned (its value as JSON), nil as `null`, or the exception.
    ///
    /// - `block`: the handler block, holding the `PendingCall`.
    /// - `result`: what the script returned, or nil.
    /// - `error_object`: the `NSError`, or nil.
    fn onScriptDone(block: *anyopaque, result: mod.Id, error_object: mod.Id) callconv(.c) void {
        const callback = Self.takePending(block).script orelse return;
        delivering += 1;
        defer delivering -= 1;
        // No pool of its own: see `NativePage.report`.
        if (error_object != null) return callback.call(.{ .failure = Self.scriptFailure(error_object) });
        if (result == null) return callback.call(.{ .json = "null" });
        if (mod.ObjectiveC.send(u8, result, "isKindOfClass:", .{mod.ObjectiveC.class("NSString")}) == 0) {
            return callback.call(.{ .failure = "The script returned something other than text." });
        }
        callback.call(.{ .json = mod.ObjectiveC.utf8(result) });
    }

    /// The completion handler of `takeSnapshot`: the picture as PNG, or why
    /// there is none.
    ///
    /// - `block`: the handler block, holding the `PendingCall`.
    /// - `image`: the `NSImage`, or nil.
    /// - `error_object`: the `NSError`, or nil.
    fn onSnapshotDone(block: *anyopaque, image: mod.Id, error_object: mod.Id) callconv(.c) void {
        const callback = Self.takePending(block).snapshot orelse return;
        delivering += 1;
        defer delivering -= 1;
        if (error_object != null) {
            const description = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, error_object, "localizedDescription", .{}));
            return callback.call(.{ .failure = if (description.len > 0) description else "The page could not be pictured." });
        }
        if (image == null) return callback.call(.{ .failure = "The page could not be pictured." });
        const tiff = mod.ObjectiveC.send(mod.Id, image, "TIFFRepresentation", .{});
        const bitmap = if (tiff != null) mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSBitmapImageRep"), "imageRepWithData:", .{tiff}) else null;
        const properties = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSDictionary"), "dictionary", .{});
        const png = if (bitmap != null) mod.ObjectiveC.send(mod.Id, bitmap, "representationUsingType:properties:", .{ bitmap_file_type_png, properties }) else null;
        if (png == null) return callback.call(.{ .failure = "The picture could not be encoded." });
        const length = mod.ObjectiveC.send(u64, png, "length", .{});
        const bytes = mod.ObjectiveC.send(?[*]const u8, png, "bytes", .{}) orelse return callback.call(.{ .failure = "The picture could not be encoded." });
        callback.call(.{ .png = bytes[0..@intCast(length)] });
    }

    /// Frees a completion handler's `PendingCall`, handing back what to answer.
    ///
    /// - `block`: the handler block, holding the call.
    /// - Returns: the call's callbacks, both null when its page's destruction answered it already.
    fn takePending(block: *anyopaque) PendingCall {
        const pending: *PendingCall = @ptrCast(@alignCast(mod.ObjectiveCBlock(fn (*anyopaque, mod.Id, mod.Id) callconv(.c) void).contextOf(block).?));
        defer std.heap.c_allocator.destroy(pending);
        if (pending.native == null) return .{ .native = null };
        pending.unlink();
        return pending.*;
    }

    /// Answers every call still waiting on a page being destroyed, so no
    /// caller waits on a page that is gone; their records stay for WebKit's
    /// handlers, which then answer nothing.
    ///
    /// - `native`: the page.
    fn answerPending(native: *NativePage) void {
        var waiting = native.pending;
        native.pending = null;
        while (waiting) |pending| {
            // Read before the callback runs: it is the app's code.
            waiting = pending.next;
            pending.native = null;
            pending.next = null;
            pending.previous = null;
            pending.answerClosed();
        }
    }

    /// Why a script failed: the exception's message WebKit passes along,
    /// else the error's description.
    ///
    /// - `error_object`: the `NSError`.
    /// - Returns: the text, valid while the error lives.
    fn scriptFailure(error_object: mod.Id) []const u8 {
        const info = mod.ObjectiveC.send(mod.Id, error_object, "userInfo", .{});
        if (info != null) {
            const message = mod.ObjectiveC.send(mod.Id, info, "objectForKey:", .{mod.ObjectiveC.string(exception_message_key)});
            if (message != null and mod.ObjectiveC.send(u8, message, "isKindOfClass:", .{mod.ObjectiveC.class("NSString")}) != 0) {
                const text = mod.ObjectiveC.utf8(message);
                if (text.len > 0) return text;
            }
        }
        const description = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, error_object, "localizedDescription", .{}));
        return if (description.len > 0) description else "The script failed.";
    }

    /// The view's Web Inspector (`_WKInspector`), when this WebKit has one.
    ///
    /// - `web_view`: the `WKWebView`.
    /// - Returns: the inspector, or null.
    fn inspectorOf(web_view: mod.Id) ?mod.Id {
        if (mod.ObjectiveC.send(u8, web_view, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed("_inspector")}) == 0) return null;
        const inspector = mod.ObjectiveC.send(mod.Id, web_view, "_inspector", .{});
        if (inspector == null) return null;
        for ([_][:0]const u8{ "show", "close" }) |name| {
            if (mod.ObjectiveC.send(u8, inspector, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed(name)}) == 0) return null;
        }
        return inspector;
    }

    /// Sets the page's media volume through WebKit's INTERNAL API (only built
    /// in with `AppOptions.webkit_private_api`; never for the Mac App Store).
    ///
    /// - `handle`: the page.
    /// - `volume`: the level, 0…1.
    fn setMediaVolume(handle: *anyopaque, volume: f32) void {
        Self.applyMediaVolume(Self.nativeOf(handle).view, volume);
    }

    /// Calls the INTERNAL `WKPageSetMediaVolume` on `web_view`'s page, after
    /// checking that this macOS has both it and `_pageRefForTransitionToWKWebView`
    /// (an Objective-C exception would abort the process); missing, logs once
    /// and does nothing.
    ///
    /// - `web_view`: the `WKWebView`.
    /// - `volume`: the level, 0…1.
    fn applyMediaVolume(web_view: mod.Id, volume: f32) void {
        if (comptime !sdl.has_webkit_private_api) return;
        const set = Self.privateSetMediaVolume() orelse return Self.logMediaVolumeMissing("WKPageSetMediaVolume");
        if (mod.ObjectiveC.send(u8, web_view, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed("_pageRefForTransitionToWKWebView")}) == 0) {
            return Self.logMediaVolumeMissing("-[WKWebView _pageRefForTransitionToWKWebView]");
        }
        const page_ref = mod.ObjectiveC.send(?*anyopaque, web_view, "_pageRefForTransitionToWKWebView", .{}) orelse return;
        set(page_ref, volume);
    }

    /// WebKit's INTERNAL `WKPageSetMediaVolume`, looked up in the loaded images.
    ///
    /// - Returns: the function, or null when this macOS has none.
    fn privateSetMediaVolume() ?*const fn (page: ?*anyopaque, volume: f32) callconv(.c) void {
        // `RTLD_DEFAULT`: every image loaded, WebKit among them.
        const every_image: ?*anyopaque = @ptrFromInt(@as(usize, @bitCast(@as(isize, -2))));
        const symbol = std.c.dlsym(every_image, "WKPageSetMediaVolume") orelse return null;
        return @ptrCast(@alignCast(symbol));
    }

    /// Logs, once, that this macOS lacks a piece of the private media-volume API.
    ///
    /// - `what`: the missing function or method.
    fn logMediaVolumeMissing(what: []const u8) void {
        if (media_volume_missing_logged) return;
        media_volume_missing_logged = true;
        log.warn("WebKit's internal {s} is missing on this macOS; the media volume stays as the page plays it", .{what});
    }

    /// The live page whose view is `web_view`.
    ///
    /// - `web_view`: the `WKWebView`.
    /// - Returns: the page, or null for one already freed.
    fn pageFor(web_view: mod.Id) ?*NativePage {
        var node = first;
        while (node) |native| : (node = native.next) {
            if (native.view == web_view) return native;
        }
        return null;
    }

    /// `-[ZigguiWebBridge userContentController:didReceiveScriptMessage:]`:
    /// hands the page a message posted from the main frame of its trusted
    /// origin with a string body; any other is dropped, with a warning.
    ///
    /// - `receiver`: the handler; unused.
    /// - `selector`: the selector sent; unused.
    /// - `controller`: the content controller that delivered it; unused.
    /// - `message`: the `WKScriptMessage`.
    fn onMessage(receiver: mod.Id, selector: mod.Id, controller: mod.Id, message: mod.Id) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = controller;
        const native = Self.pageFor(mod.ObjectiveC.send(mod.Id, message, "webView", .{})) orelse return;
        // Any frame can post, and the view follows links off the first origin:
        // without these checks an embedded third-party frame, or whatever site
        // a link led to, could reach the app.
        const frame = mod.ObjectiveC.send(mod.Id, message, "frameInfo", .{});
        if (mod.ObjectiveC.send(u8, frame, "isMainFrame", .{}) == 0) {
            log.warn("bridge ignored a message from a subframe", .{});
            return;
        }
        const current = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.send(mod.Id, frame, "request", .{}), "URL", .{});
        if (!Self.sameOrigin(native.trusted_url, current)) {
            log.warn("bridge ignored a message from outside the loaded origin", .{});
            return;
        }
        const body = mod.ObjectiveC.send(mod.Id, message, "body", .{});
        // `UTF8String` on anything but a string is a message it does not answer.
        if (body == null or mod.ObjectiveC.send(u8, body, "isKindOfClass:", .{mod.ObjectiveC.class("NSString")}) == 0) {
            log.warn("bridge received a non-string body", .{});
            return;
        }
        delivering += 1;
        defer delivering -= 1;
        native.page.receive(.{
            .bridge = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, message, "name", .{})),
            .body = mod.ObjectiveC.utf8(body),
        });
    }

    /// `-[ZigguiWebObserver observeValueForKeyPath:ofObject:change:context:]`:
    /// the view's address, title or history changed.
    ///
    /// - `receiver`: the observer; unused.
    /// - `selector`: the selector sent; unused.
    /// - `key_path`: the property that changed; unused.
    /// - `object`: the `WKWebView`.
    /// - `change`: the change dictionary; unused.
    /// - `context`: the context registered; unused.
    fn onObserve(receiver: mod.Id, selector: mod.Id, key_path: mod.Id, object: mod.Id, change: mod.Id, context: ?*anyopaque) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = key_path;
        _ = change;
        _ = context;
        if (Self.pageFor(object)) |native| native.report();
    }

    /// `-[ZigguiWebNavigation webView:didFail(Provisional)Navigation:withError:]`:
    /// keeps the error's description as the failure; a cancelled load (a
    /// newer one, the user) is none.
    ///
    /// - `receiver`: the delegate; unused.
    /// - `selector`: the selector sent; unused.
    /// - `web_view`: the `WKWebView`.
    /// - `navigation`: the navigation; unused.
    /// - `error_object`: the `NSError`.
    fn onFail(receiver: mod.Id, selector: mod.Id, web_view: mod.Id, navigation: mod.Id, error_object: mod.Id) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = navigation;
        const native = Self.pageFor(web_view) orelse return;
        if (mod.ObjectiveC.send(i64, error_object, "code", .{}) == url_error_cancelled) return;
        // No pool of its own: see `NativePage.report`.
        const description = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, error_object, "localizedDescription", .{}));
        const text = if (description.len > 0) description else "The page could not be loaded.";
        const length = views.DisplayText.fitLength(text, native.failure.len);
        native.failure_length = length;
        @memcpy(native.failure[0..length], text[0..length]);
        native.report();
    }

    /// `-[ZigguiWebNavigation webView:decidePolicyForNavigationAction:decisionHandler:]`:
    /// a link marked to download (`<a download>`) downloads; anything else goes ahead.
    ///
    /// - `receiver`: the delegate; unused.
    /// - `selector`: the message; unused.
    /// - `web_view`: the `WKWebView`; unused.
    /// - `action`: the navigation action.
    /// - `handler`: the decision handler.
    fn onDecideAction(receiver: mod.Id, selector: mod.Id, web_view: mod.Id, action: mod.Id, handler: *anyopaque) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = web_view;
        const download = mod.ObjectiveC.send(u8, action, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed("shouldPerformDownload")}) != 0 and
            mod.ObjectiveC.send(u8, action, "shouldPerformDownload", .{}) != 0;
        mod.ObjectiveCBlock(DecisionInvoke).invokerOf(handler)(handler, if (download) policy_download else policy_allow);
    }

    /// `-[ZigguiWebNavigation webView:decidePolicyForNavigationResponse:decisionHandler:]`:
    /// a response the page cannot show, or one sent as an attachment, downloads;
    /// anything else shows.
    ///
    /// - `receiver`: the delegate; unused.
    /// - `selector`: the message; unused.
    /// - `web_view`: the `WKWebView`; unused.
    /// - `navigation_response`: the navigation response.
    /// - `handler`: the decision handler.
    fn onDecideResponse(receiver: mod.Id, selector: mod.Id, web_view: mod.Id, navigation_response: mod.Id, handler: *anyopaque) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = web_view;
        const shows = mod.ObjectiveC.send(u8, navigation_response, "canShowMIMEType", .{}) != 0;
        const download = !shows or Self.isAttachment(mod.ObjectiveC.send(mod.Id, navigation_response, "response", .{}));
        mod.ObjectiveCBlock(DecisionInvoke).invokerOf(handler)(handler, if (download) policy_download else policy_allow);
    }

    /// Whether a response is sent as an attachment (`Content-Disposition: attachment`).
    ///
    /// - `response`: the `NSURLResponse`.
    /// - Returns: true for an attachment.
    fn isAttachment(response: mod.Id) bool {
        if (response == null or mod.ObjectiveC.send(u8, response, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed("valueForHTTPHeaderField:")}) == 0) return false;
        const value = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, response, "valueForHTTPHeaderField:", .{mod.ObjectiveC.string("Content-Disposition")}));
        return std.ascii.startsWithIgnoreCase(std.mem.trim(u8, value, " "), "attachment");
    }

    /// `-[ZigguiWebNavigation webView:navigationAction:didBecomeDownload:]` and
    /// its `navigationResponse:` twin: the download is followed for the page.
    ///
    /// - `receiver`: the delegate; unused.
    /// - `selector`: the message; unused.
    /// - `web_view`: the `WKWebView`.
    /// - `navigation`: the action or response; unused.
    /// - `download`: the `WKDownload`.
    fn onBecameDownload(receiver: mod.Id, selector: mod.Id, web_view: mod.Id, navigation: mod.Id, download: mod.Id) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = navigation;
        const native = Self.pageFor(web_view) orelse return;
        mod.WkDownloadDelegate.adopt(download, native.page);
    }

    /// `-[ZigguiWebNavigation _webView:contextMenuDidCreateDownload:]`, WebKit's
    /// INTERNAL hook for the context menu's Download Linked File (built in only
    /// with `AppOptions.webkit_private_api`): the download is followed for the page.
    ///
    /// - `receiver`: the delegate; unused.
    /// - `selector`: the message; unused.
    /// - `web_view`: the `WKWebView`.
    /// - `download`: the `WKDownload`.
    fn onContextMenuDownload(receiver: mod.Id, selector: mod.Id, web_view: mod.Id, download: mod.Id) callconv(.c) void {
        _ = receiver;
        _ = selector;
        const native = Self.pageFor(web_view) orelse return;
        mod.WkDownloadDelegate.adopt(download, native.page);
    }

    /// `-[ZigguiWebUI webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:]`:
    /// a page asked for a new window (`target="_blank"`, `window.open`); its
    /// address goes to `WebPage.requestOpen`, and WebKit gets no web view of
    /// its own (nil), so it opens nothing itself.
    ///
    /// - `receiver`: the delegate.
    /// - `selector`: the message.
    /// - `web_view`: the asking `WKWebView`.
    /// - `configuration`: the configuration a new view would take; unused.
    /// - `action`: the navigation action, holding the request.
    /// - `features`: the window's features; unused.
    /// - Returns: nil.
    fn onCreateWebView(receiver: mod.Id, selector: mod.Id, web_view: mod.Id, configuration: mod.Id, action: mod.Id, features: mod.Id) callconv(.c) mod.Id {
        _ = receiver;
        _ = selector;
        _ = configuration;
        _ = features;
        const native = Self.pageFor(web_view) orelse return null;
        const request = mod.ObjectiveC.send(mod.Id, action, "request", .{});
        const address = mod.ObjectiveC.send(mod.Id, request, "URL", .{});
        const url = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, address, "absoluteString", .{}));
        if (url.len == 0) return null;
        delivering += 1;
        defer delivering -= 1;
        native.page.requestOpen(url);
        return null;
    }

    /// `-[ZigguiWebNavigation webView:didCommitNavigation:]`: a page started
    /// showing, so no failure stands.
    ///
    /// - `receiver`: the delegate; unused.
    /// - `selector`: the selector sent; unused.
    /// - `web_view`: the `WKWebView`.
    /// - `navigation`: the navigation; unused.
    fn onCommit(receiver: mod.Id, selector: mod.Id, web_view: mod.Id, navigation: mod.Id) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = navigation;
        const native = Self.pageFor(web_view) orelse return;
        // Keep the page's volume across a navigation that swaps its web
        // process. WebKit drops a set equal to the level it last had, and one
        // set before the page had a process may never have reached it, so
        // nudge it off and back: the second set is always sent.
        if (sdl.has_webkit_private_api and native.page.media_volume != 1) {
            const level = native.page.media_volume;
            Self.applyMediaVolume(native.view, if (level > 0.5) level - 0.01 else level + 0.01);
            Self.applyMediaVolume(native.view, level);
        }
        if (native.failure_length == 0) return;
        native.failure_length = 0;
        native.report();
    }

    /// Whether two `NSURL`s share an origin, by the rule every platform's
    /// web view applies (`WebOrigin.same`) to their absolute addresses.
    ///
    /// - `first_url`: one URL; nil never matches.
    /// - `second_url`: the other; nil never matches.
    /// - Returns: true when both are present and their origins agree.
    fn sameOrigin(first_url: mod.Id, second_url: mod.Id) bool {
        if (first_url == null or second_url == null) return false;
        const first_address = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, first_url, "absoluteString", .{}));
        const second_address = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, second_url, "absoluteString", .{}));
        return sdl.backends.WebOrigin.same(first_address, second_address);
    }

    /// A new instance (+1) of an `NSObject` subclass answering `methods`,
    /// registering the class on first use.
    ///
    /// - `name`: the class's name.
    /// - `methods`: the methods it answers.
    /// - Returns: the instance, or nil when the runtime will not register the class.
    fn instance(name: [*:0]const u8, methods: []const mod.ObjectiveCMethod) mod.Id {
        if (mod.ObjectiveC.defineClass(name, "NSObject", methods) == null) return null;
        return mod.ObjectiveC.new(name);
    }

    /// The page behind a handle.
    ///
    /// - `handle`: the handle `create` returned.
    /// - Returns: the page.
    fn nativeOf(handle: *anyopaque) *NativePage {
        return @ptrCast(@alignCast(handle));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

/// Fixtures for the tests below.
const TestSupport = struct {
    const Self = @This();

    /// Parses `value` into an autoreleased `NSURL`.
    ///
    /// - `value`: the address.
    /// - Returns: the URL, or nil when it will not parse.
    fn url(value: [*:0]const u8) mod.Id {
        return mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSURL"), "URLWithString:", .{mod.ObjectiveC.string(value)});
    }
};

// A view cannot be built here: it needs a window server session, which the
// test runner has none of. What is testable is that WebKit is linked and the
// runtime answers what the view is assembled from.

test {
    std.testing.refAllDecls(@This());
    // Its bodies reach the Objective-C runtime, which only macOS links.
    if (comptime sdl.os_tag == .macos) std.testing.refAllDecls(WkWebViewBackend);
}

test "wk web view backend resolves the WebKit classes it builds from" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    try std.testing.expect(mod.ObjectiveC.class("WKWebView") != null);
    try std.testing.expect(mod.ObjectiveC.class("WKWebViewConfiguration") != null);
    try std.testing.expect(mod.ObjectiveC.class("NSURLRequest") != null);
}

test "wk web view backend registers each of its classes once" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const pool = mod.ObjectiveC.pushPool();
    defer mod.ObjectiveC.popPool(pool);
    const methods = [_]mod.ObjectiveCMethod{.{ .selector = "userContentController:didReceiveScriptMessage:", .implementation = @ptrCast(&WkWebViewBackend.onMessage), .types = "v@:@@" }};
    const first_instance = WkWebViewBackend.instance("ZigguiWebBridge", &methods);
    defer mod.ObjectiveC.release(first_instance);
    // The second comes from the class the first registered.
    const second_instance = WkWebViewBackend.instance("ZigguiWebBridge", &methods);
    defer mod.ObjectiveC.release(second_instance);
    try std.testing.expect(first_instance != null and second_instance != null);
    try std.testing.expect(mod.ObjectiveC.send(u8, first_instance, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed("userContentController:didReceiveScriptMessage:")}) != 0);
}

test "wk web view backend hears only the origin it loaded" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const pool = mod.ObjectiveC.pushPool();
    defer mod.ObjectiveC.popPool(pool);
    const console = TestSupport.url("http://127.0.0.1:8080/console");
    try std.testing.expect(WkWebViewBackend.sameOrigin(console, TestSupport.url("HTTP://127.0.0.1:8080/other#frag")));
    try std.testing.expect(!WkWebViewBackend.sameOrigin(console, TestSupport.url("http://127.0.0.1:8081/console")));
    try std.testing.expect(!WkWebViewBackend.sameOrigin(console, TestSupport.url("http://example.com:8080/console")));
    try std.testing.expect(!WkWebViewBackend.sameOrigin(console, TestSupport.url("https://127.0.0.1:8080/console")));
    try std.testing.expect(!WkWebViewBackend.sameOrigin(console, null));
    // An inline page has no host: it matches only itself, never another
    // `data:` page a site could navigate to.
    const page = TestSupport.url("data:text/html;base64,PHA+");
    try std.testing.expect(WkWebViewBackend.sameOrigin(page, TestSupport.url("data:text/html;base64,PHA+")));
    try std.testing.expect(!WkWebViewBackend.sameOrigin(page, TestSupport.url("data:text/html;base64,PGI+")));
    try std.testing.expect(!WkWebViewBackend.sameOrigin(page, TestSupport.url("about:blank")));
    try std.testing.expect(!WkWebViewBackend.sameOrigin(page, console));
    // Local files are the user's own, one origin across a folder.
    try std.testing.expect(WkWebViewBackend.sameOrigin(TestSupport.url("file:///tmp/site/index.html"), TestSupport.url("file:///tmp/site/other.html")));
}

test "wk web view backend answers the navigation and edit actions it sends" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const class = mod.ObjectiveC.class("WKWebView");
    for ([_][*:0]const u8{ "goBack", "goForward", "reload", "canGoBack", "canGoForward", "stopLoading", "loadHTMLString:baseURL:", "copy:", "cut:", "paste:", "selectAll:" }) |action| {
        try std.testing.expect(mod.ObjectiveC.send(u8, class, "instancesRespondToSelector:", .{mod.ObjectiveC.selectorNamed(action)}) != 0);
    }
}

test "wk web view backend finds WebKit's internal media volume when built in" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    // Off (the default), nothing private is built in: there is nothing to find.
    if (comptime !sdl.has_webkit_private_api) {
        try std.testing.expect(WkWebViewBackend.backend.set_media_volume == null);
        try std.testing.expect(WkWebViewBackend.backend.set_developer_tools == null);
        try std.testing.expect(WkWebViewBackend.backend.show_inspector == null);
        return;
    }
    try std.testing.expect(WkWebViewBackend.backend.set_media_volume != null);
    try std.testing.expect(WkWebViewBackend.backend.set_developer_tools != null);
    try std.testing.expect(WkWebViewBackend.backend.show_inspector != null);
    try std.testing.expect(WkWebViewBackend.privateSetMediaVolume() != null);
    const class = mod.ObjectiveC.class("WKWebView");
    try std.testing.expect(mod.ObjectiveC.send(u8, class, "instancesRespondToSelector:", .{mod.ObjectiveC.selectorNamed("_pageRefForTransitionToWKWebView")}) != 0);
}

test "wk web view backend can let pages go full screen" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const class = mod.ObjectiveC.class("WKPreferences");
    try std.testing.expect(mod.ObjectiveC.send(u8, class, "instancesRespondToSelector:", .{mod.ObjectiveC.selectorNamed("setElementFullscreenEnabled:")}) != 0);
}

test "wk web view backend names the app in a page's user agent" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const pool = mod.ObjectiveC.pushPool();
    defer mod.ObjectiveC.popPool(pool);
    const configuration = mod.ObjectiveC.new("WKWebViewConfiguration");
    defer mod.ObjectiveC.release(configuration);
    try std.testing.expect(configuration != null);
    mod.ObjectiveC.send(void, configuration, "setApplicationNameForUserAgent:", .{mod.ObjectiveC.string("Version/27.2 Safari/605.1.15")});
    try std.testing.expectEqualStrings("Version/27.2 Safari/605.1.15", mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, configuration, "applicationNameForUserAgent", .{})));
}

test "wk web view backend can let Safari's Web Inspector attach" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const class = mod.ObjectiveC.class("WKWebView");
    try std.testing.expect(mod.ObjectiveC.send(u8, class, "instancesRespondToSelector:", .{mod.ObjectiveC.selectorNamed("setInspectable:")}) != 0);
}

test "wk web view backend's private pages share a store that keeps nothing on disk" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const pool = mod.ObjectiveC.pushPool();
    defer mod.ObjectiveC.popPool(pool);
    const store = WkWebViewBackend.ephemeralStore();
    try std.testing.expect(store != null);
    try std.testing.expect(store == WkWebViewBackend.ephemeralStore());
    try std.testing.expect(mod.ObjectiveC.send(u8, store, "isPersistent", .{}) == 0);
}

test "wk web view backend finds WebKit's internal developer tools on this macOS" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const preferences = mod.ObjectiveC.class("WKPreferences");
    try std.testing.expect(mod.ObjectiveC.send(u8, preferences, "instancesRespondToSelector:", .{mod.ObjectiveC.selectorNamed("_setDeveloperExtrasEnabled:")}) != 0);
    const web_view = mod.ObjectiveC.class("WKWebView");
    try std.testing.expect(mod.ObjectiveC.send(u8, web_view, "instancesRespondToSelector:", .{mod.ObjectiveC.selectorNamed("_inspector")}) != 0);
}

test "wk web view backend answers what an app's scripts and snapshots need" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const pool = mod.ObjectiveC.pushPool();
    defer mod.ObjectiveC.popPool(pool);
    const web_view = mod.ObjectiveC.class("WKWebView");
    for ([_][*:0]const u8{ "callAsyncJavaScript:arguments:inFrame:inContentWorld:completionHandler:", "takeSnapshotWithConfiguration:completionHandler:", "isLoading" }) |name| {
        try std.testing.expect(mod.ObjectiveC.send(u8, web_view, "instancesRespondToSelector:", .{mod.ObjectiveC.selectorNamed(name)}) != 0);
    }
    const world = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("WKContentWorld"), "worldWithName:", .{mod.ObjectiveC.string(WkWebViewBackend.script_world_name)});
    try std.testing.expect(world != null);
    // The same name is the same world, so every script shares it.
    try std.testing.expect(world == mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("WKContentWorld"), "worldWithName:", .{mod.ObjectiveC.string(WkWebViewBackend.script_world_name)}));
    const configuration = mod.ObjectiveC.new("WKSnapshotConfiguration");
    defer mod.ObjectiveC.release(configuration);
    try std.testing.expect(configuration != null);
    try std.testing.expect(mod.ObjectiveC.send(u8, configuration, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed("setSnapshotWidth:")}) != 0);
}

test "wk web view backend reads a script exception's message before the error's description" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const pool = mod.ObjectiveC.pushPool();
    defer mod.ObjectiveC.popPool(pool);
    const info = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSDictionary"), "dictionaryWithObject:forKey:", .{ mod.ObjectiveC.string("ReferenceError: nope"), mod.ObjectiveC.string(WkWebViewBackend.exception_message_key) });
    const with_message = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSError"), "errorWithDomain:code:userInfo:", .{ mod.ObjectiveC.string("WKErrorDomain"), @as(i64, 4), info });
    try std.testing.expectEqualStrings("ReferenceError: nope", WkWebViewBackend.scriptFailure(with_message));
    const bare = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSError"), "errorWithDomain:code:userInfo:", .{ mod.ObjectiveC.string("WKErrorDomain"), @as(i64, 4), @as(mod.Id, null) });
    try std.testing.expect(WkWebViewBackend.scriptFailure(bare).len > 0);
}

/// What the pending-call test's callbacks heard.
const TestAnswers = struct {
    const Self = @This();

    /// How many answers arrived.
    count: u32 = 0,
    /// How many were the page-closed failure.
    closed: u32 = 0,
    /// How many were a script's `null`.
    nulls: u32 = 0,

    /// Counts a script's result.
    ///
    /// - `self`: the record.
    /// - `result`: the result.
    fn script(self: *Self, result: views.WebPageScriptResult) void {
        self.count += 1;
        if (std.mem.eql(u8, result.failure, PendingCall.closed)) self.closed += 1;
        if (std.mem.eql(u8, result.json, "null")) self.nulls += 1;
    }

    /// Counts a snapshot.
    ///
    /// - `self`: the record.
    /// - `picture`: the snapshot.
    fn snapshot(self: *Self, picture: views.WebPageSnapshot) void {
        self.count += 1;
        if (std.mem.eql(u8, picture.failure, PendingCall.closed)) self.closed += 1;
    }
};

test "wk web view backend answers a page's waiting calls as it goes, and drops WebKit's late answers" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const Block = mod.ObjectiveCBlock(fn (*anyopaque, mod.Id, mod.Id) callconv(.c) void);
    var page = views.WebPage.init(std.testing.allocator);
    defer page.deinit();
    var native: NativePage = .{ .page = &page, .view = null, .controller = null, .handler = null, .observer = null, .navigation = null, .ui = null };
    var answers: TestAnswers = .{};
    const script_callback = views.WebPageScriptCallback.init(TestAnswers, &answers, TestAnswers.script);
    const snapshot_callback = views.WebPageSnapshotCallback.init(TestAnswers, &answers, TestAnswers.snapshot);

    // One answered by WebKit while the page lives: off the list, answered once.
    const answered = PendingCall.create(&native, script_callback, null).?;
    const kept_script = PendingCall.create(&native, script_callback, null).?;
    const kept_snapshot = PendingCall.create(&native, null, snapshot_callback).?;
    var block = Block.init(&WkWebViewBackend.onScriptDone, answered);
    WkWebViewBackend.onScriptDone(&block, null, null);
    try std.testing.expectEqual(@as(u32, 1), answers.nulls);
    try std.testing.expect(native.pending == kept_snapshot and kept_snapshot.next == kept_script and kept_script.next == null);

    // The page goes: both still waiting hear so at once.
    WkWebViewBackend.answerPending(&native);
    try std.testing.expect(native.pending == null);
    try std.testing.expectEqual(@as(u32, 2), answers.closed);
    try std.testing.expectEqual(@as(u32, 3), answers.count);

    // WebKit answers later: nothing more is heard, and the records are freed.
    var late_script = Block.init(&WkWebViewBackend.onScriptDone, kept_script);
    WkWebViewBackend.onScriptDone(&late_script, null, null);
    var late_snapshot = Block.init(&WkWebViewBackend.onSnapshotDone, kept_snapshot);
    WkWebViewBackend.onSnapshotDone(&late_snapshot, null, null);
    try std.testing.expectEqual(@as(u32, 3), answers.count);
}
