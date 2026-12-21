const std = @import("std");
const log = std.log.scoped(.ziggui_build);

const zon = @import("build.zig.zon");
const zigbuildx = @import("zigbuildx");
const sdl_build = @import("build/sdl_build.zig");

/// The names, paths, target, and version every build step is declared from.
const Config = struct {
    const Self = @This();

    /// The package's name, from build.zig.zon.
    name: []const u8,
    /// The gallery executable's name.
    gallery_name: []const u8,
    /// The target every step builds for.
    target: std.Build.ResolvedTarget,
    /// The optimize mode every step builds with.
    optimize: std.lang.Optimize,
    /// The package's version, from build.zig.zon.
    version: std.SemanticVersion,
    /// Whether `TerminalView` is built, over the lazy `zigtty` dependency
    /// (`-Dterminal`; on by default only when ziggui is the root build).
    terminal: bool,
    /// Whether `MarkdownView` is built, over the lazy `zigmarkgfm` dependency
    /// (`-Dmarkdown`; on by default only when ziggui is the root build).
    markdown: bool,
};

/// What `linkApp` builds the SDL runtime for.
pub const AppOptions = struct {
    const Self = @This();

    /// The target the app is built for; the one the dependency was declared with.
    target: std.Build.ResolvedTarget,
    /// The optimize mode the app is built with; the one the dependency was declared with.
    optimize: std.lang.Optimize,
    /// The Apple SDK root (`xcrun --show-sdk-path`): the macOS SDK, needed
    /// whenever macOS is an explicit `-Dtarget`, null letting Zig probe the
    /// host's; for tvOS the tvOS or tvOS simulator SDK, always required (Zig
    /// ships no tvOS libc headers).
    macos_sdk: ?[]const u8 = null,
    /// A prebuilt SDL3 (`include/` and `lib/` inside) instead of building it
    /// from the release.
    sdl3_prefix: ?[]const u8 = null,
    /// Builds in WebKit's INTERNAL (private) API where ziggui uses it, all on
    /// macOS: `WebPage.setMediaVolume` (`WKPageSetMediaVolume`), the context
    /// menu's Download Linked File reaching `WebPage.onDownload`, and in-app
    /// developer tools (`WebPage.setDeveloperTools`, `showInspector`). Private API
    /// is unsupported, can change or vanish in any macOS release, and gets an
    /// app REJECTED from the Mac App Store (review scans for its names), so it
    /// is off unless an app asks: off, neither the call nor its symbol name is
    /// in the binary. Never turn it on for an App Store build.
    webkit_private_api: bool = false,
};

/// The modules every ziggui build shares: the event loop's signal below
/// them all, the renderer, the 3D scenes, the views over them, the charts,
/// the components and the window over the views, and the core `ziggui` barrel over them all. The app
/// `ziggui` (`linkApp`) reuses the first five, so a type is the same type in
/// either barrel.
const Modules = struct {
    const Self = @This();

    /// The name the events module is registered under, for `linkApp`.
    const events_name = "ziggui_events";
    /// The name zigtask's module is registered under here, for `linkApp`.
    const task_name = "ziggui_task";
    /// The name zigrx's module is registered under here, for `linkApp`.
    const rx_name = "ziggui_rx";
    /// The name the observable module is registered under, for `linkApp`.
    const observable_name = "ziggui_observable";
    /// The name the app module (`App`'s half both builds have) is registered under, for `linkApp`.
    const app_runtime_name = "ziggui_app";
    /// The name the renderer module is registered under, for `linkApp`.
    const renderer_name = "ziggui_renderer";
    /// The name the scenes module is registered under, for `linkApp`.
    const scenes_name = "ziggui_scenes";
    /// The name the views module is registered under, for `linkApp`.
    const views_name = "ziggui_views";
    /// The name the charts module is registered under, for `linkApp`.
    const charts_name = "ziggui_charts";
    /// The name the window module is registered under, for `linkApp`.
    const window_name = "ziggui_window";
    /// The name the components module is registered under, for `linkApp`.
    const components_name = "ziggui_components";
    /// The name the terminal module is registered under, for `linkApp`.
    const terminal_name = "ziggui_terminal";
    /// The name the markdown module is registered under, for `linkApp`.
    const markdown_name = "ziggui_markdown";
    /// The name the app barrel is memoized under, so `linkApp` builds it once.
    const app_name = "ziggui_app_barrel";
    /// The name the SDL runtime module is memoized under, beside the app barrel.
    const runtime_name = "ziggui_sdl_runtime";

    /// The options each build graph's app barrel was built with, so a later
    /// `linkApp` call that passes others fails instead of getting a barrel
    /// built for the first call's.
    var app_options: std.AutoHashMapUnmanaged(*std.Build, AppOptions) = .empty;

    /// The `events` module: the event loop's signal, below every other.
    events: *std.Build.Module,
    /// The `task` module: zigtask's (`../zigtask`), the UI's end of a thread
    /// pipeline, which ziggui's loop wakes itself for (`Task.setWaker`).
    task: *std.Build.Module,
    /// The `zigrx` module: zigrx's (`../zigrx`), ReactiveX streams between
    /// threads, under `events` and re-exported as `ziggui.rx`.
    rx: *std.Build.Module,
    /// The `observable` module: values any thread sets and the UI reads, over `events`.
    observable: *std.Build.Module,
    /// The `renderer` module.
    renderer: *std.Build.Module,
    /// The `scenes` module.
    scenes: *std.Build.Module,
    /// The `views` module.
    views: *std.Build.Module,
    /// The `app` module: `App`'s statics both builds have (`AppRuntime`), over `events` and `views`.
    app_runtime: *std.Build.Module,
    /// The `charts` module.
    charts: *std.Build.Module,
    /// The `window` module: the window's frame and what belongs to it (`TitleBar`, `TabBar`, the notice and status bars, `WindowChrome`, the Settings window), over the views.
    window: *std.Build.Module,
    /// The `components` module: assembled pieces of an app (Settings panes), over the views.
    components: *std.Build.Module,
    /// The `terminal` module (`TerminalView` over zigtty), or null when the
    /// build did not ask for it or zigtty is not fetched yet.
    terminal: ?*std.Build.Module,
    /// The `markdown` module (`MarkdownView` over zigmarkgfm), or null when
    /// the build did not ask for it or zigmarkgfm is not fetched yet.
    markdown: ?*std.Build.Module,
    /// The core `ziggui` barrel, without the SDL runtime.
    core: *std.Build.Module,

    /// Declare the events, task, observable, renderer, scenes, views, app, charts, components, window, terminal
    /// (when asked for) and core `ziggui` modules.
    ///
    /// - `b`: ziggui's build graph.
    /// - `config`: the build's configuration.
    /// - Returns: the modules.
    fn init(b: *std.Build, config: Config) Self {
        // zigtask, with the target and optimize mode zigtui passes it too,
        // so a graph holding both resolves one copy; registered here so
        // `Modules.app` finds it as it finds ziggui's own.
        const task = b.dependency("zigtask", .{ .target = config.target, .optimize = config.optimize }).module("zigtask");
        b.modules.put(b.allocator, Self.task_name, task) catch @panic("oom");
        // zigrx, likewise given the target and optimize mode, so an app
        // taking it too resolves the same copy.
        const rx = b.dependency("zigrx", .{ .target = config.target, .optimize = config.optimize }).module("zigrx");
        b.modules.put(b.allocator, Self.rx_name, rx) catch @panic("oom");

        const events = b.addModule(Self.events_name, .{
            .root_source_file = b.path("src/events/module.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "task", .module = task },
                .{ .name = "zigrx", .module = rx },
            },
        });

        const observable = b.addModule(Self.observable_name, .{
            .root_source_file = b.path("src/observable/module.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "events", .module = events },
                .{ .name = "zigrx", .module = rx },
            },
        });

        const renderer = b.addModule(Self.renderer_name, .{
            .root_source_file = b.path("src/renderer/module.zig"),
            .target = config.target,
            .optimize = config.optimize,
        });
        Self.addFonts(b, renderer);

        const scenes = b.addModule(Self.scenes_name, .{
            .root_source_file = b.path("src/scenes/module.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{.{ .name = "renderer", .module = renderer }},
        });

        const views = b.addModule(Self.views_name, .{
            .root_source_file = b.path("src/views/module.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "events", .module = events },
                .{ .name = "task", .module = task },
                .{ .name = "zigrx", .module = rx },
                .{ .name = "renderer", .module = renderer },
                .{ .name = "scenes", .module = scenes },
            },
        });

        const app_runtime = b.addModule(Self.app_runtime_name, .{
            .root_source_file = b.path("src/app/module.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "events", .module = events },
                .{ .name = "views", .module = views },
            },
        });

        const charts = b.addModule(Self.charts_name, .{
            .root_source_file = b.path("src/charts/module.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "renderer", .module = renderer },
                .{ .name = "views", .module = views },
            },
        });

        const window = b.addModule(Self.window_name, .{
            .root_source_file = b.path("src/window/module.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "renderer", .module = renderer },
                .{ .name = "views", .module = views },
            },
        });

        const components = b.addModule(Self.components_name, .{
            .root_source_file = b.path("src/components/module.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "renderer", .module = renderer },
                .{ .name = "views", .module = views },
            },
        });

        const terminal = if (config.terminal) Self.terminalModule(b, config, renderer, views) else null;
        const markdown = if (config.markdown) Self.markdownModule(b, config, renderer, views) else null;

        const core = b.addModule(config.name, .{
            .root_source_file = b.path("src/module.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "events", .module = events },
                .{ .name = "task", .module = task },
                .{ .name = "zigrx", .module = rx },
                .{ .name = "observable", .module = observable },
                .{ .name = "renderer", .module = renderer },
                .{ .name = "scenes", .module = scenes },
                .{ .name = "views", .module = views },
                .{ .name = "app", .module = app_runtime },
                .{ .name = "charts", .module = charts },
                .{ .name = "window", .module = window },
                .{ .name = "components", .module = components },
            },
        });
        if (terminal) |module| core.addImport("terminal", module);
        if (markdown) |module| core.addImport("markdown", module);
        core.addOptions("config", Self.barrelOptions(b, false, terminal != null, markdown != null));

        const self = Self{ .events = events, .task = task, .rx = rx, .observable = observable, .renderer = renderer, .scenes = scenes, .views = views, .app_runtime = app_runtime, .charts = charts, .components = components, .window = window, .terminal = terminal, .markdown = markdown, .core = core };
        return self;
    }

    /// The `terminal` module: `TerminalView` and its state, drawing a zigtty
    /// `VtScreen`. zigtty is a lazy dependency, fetched only here; on the
    /// configure that fetches it the module is left out and the build reruns.
    ///
    /// - `b`: ziggui's build graph.
    /// - `config`: the build's configuration.
    /// - `renderer`: the renderer module.
    /// - `views`: the views module.
    /// - Returns: the module, or null until zigtty is fetched.
    fn terminalModule(b: *std.Build, config: Config, renderer: *std.Build.Module, views: *std.Build.Module) ?*std.Build.Module {
        const zigtty = (b.dependencyLazy("zigtty", .{ .target = config.target, .optimize = config.optimize }) catch null) orelse return null;
        return b.addModule(Self.terminal_name, .{
            .root_source_file = b.path("src/terminal/module.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "renderer", .module = renderer },
                .{ .name = "views", .module = views },
                .{ .name = "zigtty", .module = zigtty.module("zigtty") },
            },
        });
    }

    /// The `markdown` module: `MarkdownView` and `MarkdownDocument`, parsed
    /// by zigmarkgfm, and inline-only Markdown (`MarkdownInlineParser`,
    /// `MarkdownInlineText`). zigmarkgfm is a lazy dependency, fetched only
    /// here, with the target and optimize mode an app passes it too, so a
    /// graph holds one copy; on the configure that fetches it the module is
    /// left out and the build reruns.
    ///
    /// - `b`: ziggui's build graph.
    /// - `config`: the build's configuration.
    /// - `renderer`: the renderer module.
    /// - `views`: the views module.
    /// - Returns: the module, or null until zigmarkgfm is fetched.
    fn markdownModule(b: *std.Build, config: Config, renderer: *std.Build.Module, views: *std.Build.Module) ?*std.Build.Module {
        const zigmarkgfm = (b.dependencyLazy("zigmarkgfm", .{ .target = config.target, .optimize = config.optimize }) catch null) orelse return null;
        return b.addModule(Self.markdown_name, .{
            .root_source_file = b.path("src/markdown/module.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "renderer", .module = renderer },
                .{ .name = "views", .module = views },
                .{ .name = "zigmarkgfm", .module = zigmarkgfm.module("zigmarkgfm") },
            },
        });
    }

    /// The app `ziggui`: the core barrel plus the SDL runtime, built once per
    /// build graph and memoized there. Panics when `options` builds for
    /// another target or optimize mode than the graph's renderer, or differs
    /// from the options an earlier call built the barrel with.
    ///
    /// - `b`: ziggui's build graph (the dependency's, from `linkApp`).
    /// - `options`: the target, optimize mode, SDK and SDL source.
    /// - Returns: the app `ziggui` module.
    fn app(b: *std.Build, options: AppOptions) *std.Build.Module {
        const events = b.modules.get(Self.events_name).?;
        const task = b.modules.get(Self.task_name).?;
        const rx = b.modules.get(Self.rx_name).?;
        const observable = b.modules.get(Self.observable_name).?;
        const renderer = b.modules.get(Self.renderer_name).?;
        const scenes = b.modules.get(Self.scenes_name).?;
        const views = b.modules.get(Self.views_name).?;
        const app_runtime = b.modules.get(Self.app_runtime_name).?;
        const charts = b.modules.get(Self.charts_name).?;
        const window = b.modules.get(Self.window_name).?;
        const components = b.modules.get(Self.components_name).?;
        const terminal = b.modules.get(Self.terminal_name);
        const markdown = b.modules.get(Self.markdown_name);
        Self.expectSameBuild(renderer.resolved_target.?, renderer.optimize.?, options);
        if (b.modules.get(Self.app_name)) |built| {
            // The first call passed the renderer's check too, so target and
            // optimize mode already agree with it.
            const first = Self.app_options.get(b).?;
            Self.expectSamePath("macos_sdk", first.macos_sdk, options.macos_sdk);
            Self.expectSamePath("sdl3_prefix", first.sdl3_prefix, options.sdl3_prefix);
            return built;
        }

        // SDL's headers come in through translate-c (`@cImport` is gone in Zig 0.17).
        const sdl_c = b.addTranslateC(.{
            .root_source_file = b.path("src/sdl/c.h"),
            .target = options.target,
            .optimize = options.optimize,
            .link_libc = true,
        });
        // The Vulkan headers SDL bundles, for the ray tracer on SDL's Vulkan
        // device; translated empty where it is not built (`vulkan_interop`).
        const vulkan_c = b.addTranslateC(.{
            .root_source_file = b.path("src/sdl/gpu/vulkan.h"),
            .target = options.target,
            .optimize = options.optimize,
            .link_libc = true,
        });
        const sdl = b.createModule(.{
            .root_source_file = b.path("src/sdl/module.zig"),
            .target = options.target,
            .optimize = options.optimize,
            .link_libc = true,
            .imports = &.{
                .{ .name = "events", .module = events },
                .{ .name = "task", .module = task },
                .{ .name = "zigrx", .module = rx },
                .{ .name = "renderer", .module = renderer },
                .{ .name = "scenes", .module = scenes },
                .{ .name = "views", .module = views },
                .{ .name = "app", .module = app_runtime },
                .{ .name = "sdl_c", .module = sdl_c.createModule() },
                .{ .name = "vulkan_c", .module = vulkan_c.createModule() },
            },
        });
        // Zig ships no tvOS libc headers: the SDK's serve translate-c and the runtime.
        if (options.target.result.os.tag == .tvos) {
            const sdk = options.macos_sdk orelse std.debug.panic("ziggui linkApp: a tvOS target needs AppOptions.macos_sdk, the tvOS SDK root", .{});
            const include = b.graph.cwdRelativePath(b.fmt("{s}/usr/include", .{sdk}));
            sdl_c.addSystemIncludePath(include);
            vulkan_c.addSystemIncludePath(include);
        }
        Self.linkSdl(b, sdl, sdl_c, vulkan_c, options);
        sdl.addOptions("sdl_config", Self.runtimeOptions(b, options));
        // src/sdl/macos/: cocoa.zig reaches AppKit (the unified title bar, the
        // menu bar, template tray icons) through the Objective-C runtime,
        // av_foundation_player.zig AVFoundation, Core Media and Core Animation
        // (`VideoPlayer`), core_audio_outputs.zig Core Audio (`AudioOutputs`),
        // wk_web_view_backend.zig WebKit (`WebView`), la_context_backend.zig
        // LocalAuthentication (`AuthenticationContext`), and
        // sec_item_keychain_backend.zig Security and Core Foundation (`Keychain`),
        // and un_user_notification_backend.zig UserNotifications (`UserNotifications`),
        // and av_foundation_capture.zig AVFoundation and CoreMediaIO (`CaptureSession`,
        // with iPhone and iPad screens on USB).
        if (options.target.result.os.tag == .macos) {
            if (options.macos_sdk) |sdk| Self.addMacosSdk(b, sdl, sdk);
            sdl.linkSystemLibrary("objc", .{});
            for ([_][]const u8{ "AVFoundation", "CoreMedia", "CoreGraphics", "QuartzCore", "CoreAudio", "WebKit", "LocalAuthentication", "Security", "CoreFoundation", "UserNotifications", "CoreMediaIO" }) |framework| sdl.linkFramework(framework, .{});
        }
        // tvOS's `VideoPlayer` host (`macos/av_foundation_player.zig` in UIKit:
        // AVFoundation, Core Media, Core Animation) through the Objective-C runtime.
        if (options.target.result.os.tag == .tvos) {
            Self.addMacosSdk(b, sdl, options.macos_sdk.?);
            // UIKit's headers import UIUtilities, a sub-framework.
            sdl.addSystemFrameworkPath(b.graph.cwdRelativePath(b.fmt("{s}/System/Library/SubFrameworks", .{options.macos_sdk.?})));
            sdl.linkSystemLibrary("objc", .{});
            for ([_][]const u8{ "AVFoundation", "CoreMedia", "CoreGraphics", "QuartzCore", "UIKit", "Foundation", "CoreFoundation" }) |framework| sdl.linkFramework(framework, .{});
        }

        const barrel = b.createModule(.{
            .root_source_file = b.path("src/module.zig"),
            .target = options.target,
            .optimize = options.optimize,
            .imports = &.{
                .{ .name = "events", .module = events },
                .{ .name = "task", .module = task },
                .{ .name = "zigrx", .module = rx },
                .{ .name = "observable", .module = observable },
                .{ .name = "renderer", .module = renderer },
                .{ .name = "scenes", .module = scenes },
                .{ .name = "views", .module = views },
                .{ .name = "app", .module = app_runtime },
                .{ .name = "charts", .module = charts },
                .{ .name = "window", .module = window },
                .{ .name = "components", .module = components },
                .{ .name = "sdl", .module = sdl },
            },
        });
        if (terminal) |module| barrel.addImport("terminal", module);
        if (markdown) |module| barrel.addImport("markdown", module);
        barrel.addOptions("config", Self.barrelOptions(b, true, terminal != null, markdown != null));
        b.modules.put(b.graph.arena, Self.runtime_name, sdl) catch @panic("oom");
        b.modules.put(b.graph.arena, Self.app_name, barrel) catch @panic("oom");
        Self.app_options.put(b.graph.arena, b, options) catch @panic("oom");
        return barrel;
    }

    /// The SDL runtime module (`src/sdl`) the app `ziggui` imports as `sdl`,
    /// built and linked by `app`, under the same checks and memoization.
    ///
    /// - `b`: ziggui's build graph.
    /// - `options`: the target, optimize mode, SDK and SDL source.
    /// - Returns: the SDL runtime module.
    fn runtime(b: *std.Build, options: AppOptions) *std.Build.Module {
        _ = Self.app(b, options);
        return b.modules.get(Self.runtime_name).?;
    }

    /// Panic unless `options` builds for `target` with `optimize`: one ziggui
    /// build graph builds one renderer, for one target and optimize mode.
    ///
    /// - `target`: the target the dependency was declared with.
    /// - `optimize`: the optimize mode the dependency was declared with.
    /// - `options`: the options `linkApp` was given.
    fn expectSameBuild(target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, options: AppOptions) void {
        const built = &target.result;
        const wanted = &options.target.result;
        const same_target = built.cpu.arch == wanted.cpu.arch and built.os.tag == wanted.os.tag and built.abi == wanted.abi;
        if (same_target and optimize == options.optimize) return;
        std.debug.panic(
            "ziggui linkApp: target {t}-{t}-{t} and optimize {t} differ from the {t}-{t}-{t} and {t} the dependency was declared with; " ++
                "pass b.dependency(\"ziggui\", ...) and every linkApp call the same .target and .optimize",
            .{ wanted.cpu.arch, wanted.os.tag, wanted.abi, options.optimize, built.cpu.arch, built.os.tag, built.abi, optimize },
        );
    }

    /// Panic unless a later `linkApp` call passes the path option the first did.
    ///
    /// - `name`: the option's name, for the message.
    /// - `first`: what the first call passed.
    /// - `later`: what this call passes.
    fn expectSamePath(comptime name: []const u8, first: ?[]const u8, later: ?[]const u8) void {
        const same = if (first != null and later != null) std.mem.eql(u8, first.?, later.?) else first == null and later == null;
        if (same) return;
        std.debug.panic("ziggui linkApp: .{s} = {?s} differs from the {?s} an earlier linkApp call passed; pass every call the same .{s}", .{ name, later, first, name });
    }

    /// Adds the bundled fonts (Inter and JetBrains Mono, OFL; Lucide, ISC; Noto
    /// Emoji, OFL) to a renderer module as the anonymous imports
    /// `text/ttf_font.zig` and `text/font_set.zig` embed.
    ///
    /// - `b`: ziggui's build graph.
    /// - `renderer`: a module rooted at the renderer's barrel.
    fn addFonts(b: *std.Build, renderer: *std.Build.Module) void {
        for ([_][2][]const u8{
            .{ "inter_font", "Inter.ttf" },
            .{ "inter_medium", "Inter-Medium.ttf" },
            .{ "inter_semibold", "Inter-SemiBold.ttf" },
            .{ "inter_bold", "Inter-Bold.ttf" },
            .{ "inter_italic", "Inter-Italic.ttf" },
            .{ "inter_bold_italic", "Inter-BoldItalic.ttf" },
            .{ "mono_regular", "JetBrainsMono-Regular.ttf" },
            .{ "mono_bold", "JetBrainsMono-Bold.ttf" },
            .{ "icon_font", "lucide.ttf" },
            .{ "emoji_font", "NotoEmoji.ttf" },
        }) |font| renderer.addAnonymousImport(font[0], .{ .root_source_file = b.path(b.fmt("assets/fonts/{s}", .{font[1]})) });
    }

    /// The `config` options the barrel reads: the version and whether the SDL
    /// runtime and the terminal are there.
    ///
    /// - `b`: ziggui's build graph.
    /// - `with_sdl`: whether this is the app barrel.
    /// - `with_terminal`: whether the barrel imports the `terminal` module.
    /// - `with_markdown`: whether the barrel imports the `markdown` module.
    /// - Returns: the options step.
    fn barrelOptions(b: *std.Build, with_sdl: bool, with_terminal: bool, with_markdown: bool) *std.Build.Step.Options {
        const options = b.addOptions();
        options.addOption([]const u8, "version", zon.version);
        options.addOption(bool, "with_sdl", with_sdl);
        options.addOption(bool, "with_terminal", with_terminal);
        options.addOption(bool, "with_markdown", with_markdown);
        return options;
    }

    /// The `sdl_config` options the runtime's barrel reads: whether SDL was
    /// built with `src/sdl/macos/metal_interop.m` (macOS, from the release),
    /// so `MetalInterop` can reach SDL_GPU's Metal objects, and with
    /// `src/sdl/gpu/vulkan_interop.c` (Windows and Linux, from the release),
    /// so `VulkanInterop` can reach its Vulkan ones, and with
    /// `src/sdl/windows/d3d12_interop.c` (Windows, from the release), so
    /// `D3d12Interop` can put Direct3D 12 on WARP. A prebuilt SDL
    /// (`sdl3_prefix`) has no such functions.
    ///
    /// - `b`: ziggui's build graph.
    /// - `options`: the target, optimize mode, SDK and SDL source.
    /// - Returns: the options step.
    fn runtimeOptions(b: *std.Build, options: AppOptions) *std.Build.Step.Options {
        const runtime_options = b.addOptions();
        runtime_options.addOption(bool, "metal_interop", Self.buildsMetalInterop(options));
        runtime_options.addOption(bool, "vulkan_interop", Self.buildsVulkanInterop(options));
        runtime_options.addOption(bool, "d3d12_interop", Self.buildsD3d12Interop(options));
        runtime_options.addOption(bool, "webkit_private_api", options.webkit_private_api);
        return runtime_options;
    }

    /// Whether SDL is built from the release for macOS, with
    /// `src/sdl/macos/metal_interop.m` in place of its Metal GPU backend.
    ///
    /// - `options`: the target, optimize mode, SDK and SDL source.
    /// - Returns: true for a macOS target with no `sdl3_prefix`.
    fn buildsMetalInterop(options: AppOptions) bool {
        return options.sdl3_prefix == null and options.target.result.os.tag == .macos;
    }

    /// Whether SDL is built from the release for Windows or Linux, with
    /// `src/sdl/gpu/vulkan_interop.c` in place of its Vulkan GPU backend.
    ///
    /// - `options`: the target, optimize mode, SDK and SDL source.
    /// - Returns: true for a Windows or Linux target with no `sdl3_prefix`.
    fn buildsVulkanInterop(options: AppOptions) bool {
        const os = options.target.result.os.tag;
        return options.sdl3_prefix == null and (os == .windows or os == .linux);
    }

    /// Whether SDL is built from the release for Windows, with
    /// `src/sdl/windows/d3d12_interop.c` in place of its Direct3D 12 GPU backend.
    ///
    /// - `options`: the target, optimize mode, SDK and SDL source.
    /// - Returns: true for a Windows target with no `sdl3_prefix`.
    fn buildsD3d12Interop(options: AppOptions) bool {
        return options.sdl3_prefix == null and options.target.result.os.tag == .windows;
    }

    /// Link SDL3 into the runtime: built from the release by default, or a
    /// prebuilt one from `sdl3_prefix`. On the first configure the lazy
    /// dependency may not be fetched yet; the module is left unlinked and the
    /// build reruns once it is there.
    ///
    /// - `b`: ziggui's build graph.
    /// - `sdl`: the runtime module.
    /// - `sdl_c`: the translate-c step for SDL's headers.
    /// - `vulkan_c`: the translate-c step for the Vulkan headers SDL bundles,
    ///   given them (and `ZIGGUI_VULKAN_HEADERS`) only with `vulkan_interop`.
    /// - `options`: the target, optimize mode, SDK and SDL source.
    fn linkSdl(b: *std.Build, sdl: *std.Build.Module, sdl_c: *std.Build.Step.TranslateC, vulkan_c: *std.Build.Step.TranslateC, options: AppOptions) void {
        if (options.sdl3_prefix) |prefix| {
            sdl.addIncludePath(b.graph.cwdRelativePath(b.fmt("{s}/include", .{prefix})));
            sdl.addLibraryPath(b.graph.cwdRelativePath(b.fmt("{s}/lib", .{prefix})));
            sdl.addRPath(b.graph.cwdRelativePath(b.fmt("{s}/lib", .{prefix})));
            sdl_c.addIncludePath(b.graph.cwdRelativePath(b.fmt("{s}/include", .{prefix})));
            // Not through pkg-config, which can find a system SDL3 before the prefix's.
            sdl.linkSystemLibrary("SDL3", .{ .use_pkg_config = .no });
            return;
        }
        const library = sdl_build.SdlBuild.library(b, .{
            .target = options.target,
            .optimize = options.optimize,
            .macos_sdk = options.macos_sdk,
            .metal_interop = if (Self.buildsMetalInterop(options)) b.path("src/sdl/macos/metal_interop.m") else null,
            .vulkan_interop = if (Self.buildsVulkanInterop(options)) b.path("src/sdl/gpu/vulkan_interop.c") else null,
            .d3d12_interop = if (Self.buildsD3d12Interop(options)) b.path("src/sdl/windows/d3d12_interop.c") else null,
        }) orelse return;
        sdl.linkLibrary(library);
        sdl_c.addIncludePath(library.getEmittedIncludeTree());
        if (Self.buildsVulkanInterop(options)) {
            // Fetched already: `library` came from it.
            const source = (b.dependencyLazy("sdl", .{}) catch null) orelse return;
            vulkan_c.addSystemIncludePath(source.path("src/video/khronos"));
            vulkan_c.defineCMacro("ZIGGUI_VULKAN_HEADERS", "1");
        }
    }

    /// Point a module at a macOS SDK's headers, frameworks and libraries,
    /// which Zig does not probe for an explicit macOS target.
    ///
    /// - `b`: ziggui's build graph.
    /// - `module`: the module to point.
    /// - `sdk`: the SDK root.
    fn addMacosSdk(b: *std.Build, module: *std.Build.Module, sdk: []const u8) void {
        module.addSystemIncludePath(b.graph.cwdRelativePath(b.fmt("{s}/usr/include", .{sdk})));
        module.addSystemFrameworkPath(b.graph.cwdRelativePath(b.fmt("{s}/System/Library/Frameworks", .{sdk})));
        module.addLibraryPath(b.graph.cwdRelativePath(b.fmt("{s}/usr/lib", .{sdk})));
    }
};

/// The steps built on ziggui's own SDL runtime, the gallery and `test-sdl`,
/// declared only when ziggui is the root build.
const AppSteps = struct {
    const Self = @This();

    /// Reads the SDL options and declares the gallery's steps and `test-sdl`.
    ///
    /// Both build on the SDL runtime, so declaring them fetches SDL; `build`
    /// calls this only when ziggui is the root build. For a target SDL does
    /// not build for (macOS, Windows and Linux only) the steps are left out,
    /// so `lib` and `test` still configure.
    ///
    /// - `b`: the build graph.
    /// - `config`: the build's configuration.
    /// - `filters`: the `-Dtest-filter` filters `test-sdl` passes on.
    /// - Returns: nothing on success; propagates macOS SDK resolution failure.
    fn declare(b: *std.Build, config: Config, filters: []const []const u8) !void {
        const sdl3_prefix = b.option([]const u8, "sdl3-prefix", "SDL3 install prefix (include/ and lib/ inside) instead of building the release");
        // Windows executables are GUI-subsystem by default so launching one opens
        // no console; `-Dwindows-console` keeps it (log output, `--screenshot`).
        const windows_console = b.option(bool, "windows-console", "Build the Windows gallery as a console app (shows log output)") orelse false;
        // Off by default: private WebKit API is unsupported and blocks the Mac App Store.
        const webkit_private_api = b.option(bool, "webkit-private-api", "Build in WebKit's internal API (macOS media volume, Download Linked File, in-app developer tools); never for the Mac App Store") orelse false;
        // A packaged gallery reads its fixtures where the package installs them.
        const gallery_data = b.option([]const u8, "gallery-data", "Where the gallery reads its fixtures (default: this checkout's fixtures/); a Linux package's is /usr/" ++ Gallery.package_data);
        switch (config.target.result.os.tag) {
            .macos, .windows, .linux, .tvos => {},
            else => |os| {
                log.info("no gallery or test-sdl for {t}: SDL3 builds for macOS, Windows, Linux and tvOS only", .{os});
                return;
            },
        }
        // An explicit macOS target needs the SDK spelled out for AppKit and Metal.
        const xcode = try zigbuildx.Xcode.initFor(b, config.target);
        const options = AppOptions{
            .target = config.target,
            .optimize = config.optimize,
            .macos_sdk = if (xcode.loaded) xcode.sdk else null,
            .sdl3_prefix = sdl3_prefix,
            .webkit_private_api = webkit_private_api,
        };
        // tvOS has no gallery (a desktop app); its runtime is checked by `test-sdl`.
        if (config.target.result.os.tag != .tvos) Gallery.declare(b, config, options, windows_console, gallery_data);
        SdlTests.declare(b, config, options, filters);
    }
};

/// The gallery executable and its steps.
const Gallery = struct {
    const Self = @This();

    /// Where a Linux package installs the fixtures, under `/usr`; build the
    /// package with `-Dgallery-data=/usr/` and this (`make linux-deb` does).
    const package_data = "share/ziggui-gallery";
    /// The fixture folders the gallery reads, under `fixtures/` and the data directory.
    const fixture_folders = [_][]const u8{ "file_browser", "fonts" };

    /// The `gallery_config` options the gallery barrel reads: where the
    /// fixtures it shows live, found from the build root so the gallery
    /// finds them from any working directory.
    ///
    /// - `b`: ziggui's build graph.
    /// - `data`: the directory holding the fixture folders, or null for the
    ///   checkout's `fixtures/` (the tests', and a gallery run in place).
    /// - Returns: the options step.
    fn configOptions(b: *std.Build, data: ?[]const u8) *std.Build.Step.Options {
        const root = data orelse (b.root.joinString(b.graph.arena, "fixtures") catch @panic("oom"));
        const gallery_options = b.addOptions();
        gallery_options.addOption([]const u8, "fixtures_path", b.pathJoin(&.{ root, "file_browser" }));
        gallery_options.addOption([]const u8, "fonts_path", b.pathJoin(&.{ root, "fonts" }));
        gallery_options.addOption([:0]const u8, "product_name", Self.productName(b));
        return gallery_options;
    }

    /// The name the gallery shows itself by (its window, its top bar, its
    /// notifications): package.zon's `product_name`, as its bundle is named.
    /// `ziggui` when ziggui is another package's dependency (the gallery
    /// never runs there) or the file names none.
    ///
    /// - `b`: ziggui's build graph.
    /// - Returns: the name, in the build's arena.
    fn productName(b: *std.Build) [:0]const u8 {
        const fallback = "ziggui";
        if (b.dep_prefix.len != 0) return fallback;
        const info = zigbuildx.Package.readInfo(b) orelse return fallback;
        if (info.product_name.len == 0) return fallback;
        return b.allocator.dupeSentinel(u8, info.product_name, 0) catch @panic("oom");
    }

    /// Every file of the fixture folders, as a package installs them under
    /// `/usr/share/ziggui-gallery` (dot files included: the file browser shows them).
    ///
    /// - `b`: ziggui's build graph.
    /// - Returns: the files, in the build's arena.
    fn fixtureFiles(b: *std.Build) []const zigbuildx.PackageFile {
        const io = b.graph.io;
        var files: std.ArrayList(zigbuildx.PackageFile) = .empty;
        for (fixture_folders) |folder| {
            const relative = b.pathJoin(&.{ "fixtures", folder });
            const absolute = b.root.joinString(b.graph.arena, relative) catch @panic("oom");
            var dir = std.Io.Dir.cwd().openDir(io, absolute, .{ .iterate = true }) catch |err| std.debug.panic("cannot open {s}: {s}", .{ absolute, @errorName(err) });
            defer dir.close(io);
            var walker = dir.walk(b.allocator) catch @panic("oom");
            defer walker.deinit();
            while (walker.next(io) catch |err| std.debug.panic("cannot list {s}: {s}", .{ relative, @errorName(err) })) |entry| {
                if (entry.kind != .file) continue;
                files.append(b.allocator, .{
                    .path = b.path(b.pathJoin(&.{ relative, entry.path })),
                    .dest = b.pathJoin(&.{ package_data, folder, entry.path }),
                }) catch @panic("oom");
            }
        }
        return files.items;
    }

    /// Declares the gallery executable and its `gallery`, `gallery-app`,
    /// `run-gallery` and `package` steps.
    ///
    /// The executable builds the gallery on the app `ziggui`, which links SDL3.
    /// `gallery` installs it as `bin/ziggui-gallery` (the headless checks run
    /// it there); `gallery-app` installs it as its platform's app, laid out by
    /// `zigbuildx.App`: on macOS `<product_name>.app` at the top of the prefix
    /// (`Info.plist` from build.zig.zon, the `.icns` icon, unsigned), on Linux
    /// the executable with a desktop entry and icon. No step is part of the
    /// default install.
    ///
    /// - `b`: the build graph.
    /// - `config`: the build's configuration.
    /// - `options`: the app `ziggui`'s target, optimize mode, SDK and SDL source.
    /// - `windows_console`: whether a Windows gallery keeps its console.
    /// - `data`: where the gallery reads its fixtures (`-Dgallery-data`), or null for the checkout's.
    fn declare(b: *std.Build, config: Config, options: AppOptions, windows_console: bool, data: ?[]const u8) void {
        const app_module = Modules.app(b, options);

        const gallery_module = b.createModule(.{
            .root_source_file = b.path("gallery/module.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{.{ .name = config.name, .module = app_module }},
        });
        gallery_module.addOptions("gallery_config", Self.configOptions(b, data));
        // The ImageLoader card's image: the gallery's own icon, as an app's fetch would hand it bytes.
        gallery_module.addAnonymousImport("gallery_icon_png", .{ .root_source_file = b.path("assets/icon/zigz.png") });

        const gallery = b.addExecutable(.{
            .name = config.gallery_name,
            .root_module = b.createModule(.{
                .root_source_file = b.path("gallery/main.zig"),
                .target = config.target,
                .optimize = config.optimize,
                .link_libc = true,
                .imports = &.{
                    .{ .name = "gallery", .module = gallery_module },
                    .{ .name = config.name, .module = app_module },
                },
            }),
        });
        // The app icon (assets/icon): on Windows the multi-size .ico is embedded
        // as a resource for Explorer, the title bar and the taskbar.
        if (config.target.result.os.tag == .windows) {
            gallery.root_module.addWin32ResourceFile(.{ .file = b.path("assets/icon/ziggui.rc") });
            if (!windows_console) gallery.subsystem = .windows;
        }

        const gallery_install = b.addInstallArtifact(gallery, .{});
        const gallery_step = b.step("gallery", "Build the component gallery");
        gallery_step.dependOn(&gallery_install.step);

        // Support arguments like: `zig build run-gallery -- --dark`
        const gallery_run = b.addRunArtifact(gallery);
        gallery_run.step.dependOn(&gallery_install.step);
        gallery_run.addPassthruArgs();

        const gallery_run_step = b.step("run-gallery", "Run the component gallery");
        gallery_run_step.dependOn(&gallery_run.step);

        const app_step = b.step("gallery-app", "Build the component gallery as an app (a .app bundle on macOS)");
        // The app's name and bundle identifier are package.zon's
        // (`product_name`, `product_bundle_identifier`): the macOS bundle, the
        // desktop entry's Name and the packages all take them from there, and
        // the Linux files (bin/, the .desktop, the icon) its package `name`
        // (`ziggui-gallery`), as Linux names them. Without them
        // `gallery-app` and `package` fail, the latter saying what is wrong
        // with the file, and nothing else does.
        const named = zigbuildx.Package.readInfo(b);
        const info = named orelse zigbuildx.PackageInfo{};
        if (info.product_name.len == 0 or info.product_bundle_identifier.len == 0) {
            const message = if (named == null) "package.zon does not read; zig build package says why" else "package.zon must set product_name and product_bundle_identifier, which name the gallery app";
            app_step.dependOn(&b.addFail(message).step);
            if (named == null) {
                // The package step reads package.zon before anything else, so it reports the file's own problem.
                _ = zigbuildx.Package.add(b, .{ .programs = &.{gallery} });
            } else {
                b.step(zigbuildx.Package.step_name, "Build installable packages for -Dtarget's OS into zig-out/package").dependOn(&b.addFail(message).step);
            }
            return;
        }
        const bundle: zigbuildx.AppBundle = .{
            .name = info.product_name,
            .identifier = info.product_bundle_identifier,
            .linux_name = info.name,
            .version = zon.version,
            .exe = gallery,
            .icns = b.path("assets/icon/zigz.icns"),
            .png = b.path("assets/icon/zigz.png"),
            .comment = "Every ziggui component, in every theme",
            // The Media Audio section's voice memos record from the
            // microphone, which macOS allows only an app that says why.
            .plist_extra = "    <key>NSMicrophoneUsageDescription</key>\n    <string>The gallery records voice memos from the microphone.</string>\n" ++
                "    <key>NSCameraUsageDescription</key>\n    <string>The gallery shows a camera, or an iPhone's or iPad's screen on USB, live.</string>",
        };
        app_step.dependOn(zigbuildx.App.addInstall(b, bundle, null));

        // `zig build package`: the gallery as a .deb and an .rpm for a Linux
        // target, its fixtures under /usr/share/ziggui-gallery (`make
        // linux-deb` builds it reading them there), or a .dmg on a Mac, into
        // zig-out/package; what the package says of itself is package.zon's.
        const linux = options.target.result.os.tag == .linux;
        _ = zigbuildx.Package.add(b, .{ .app = bundle, .files = if (linux) Self.fixtureFiles(b) else &.{} });
    }
};

/// The SDL runtime's unit tests, which `zig build test` never builds: it
/// stays headless and never compiles or links SDL.
const SdlTests = struct {
    const Self = @This();

    /// Declares `test-sdl`: one test compile rooted at the SDL runtime module,
    /// built and linked as for an app. For the host's OS and CPU it runs the
    /// tests; for any other `-Dtarget` it only compiles and links them, which
    /// checks that platform's code (`-Dtarget=x86_64-windows`,
    /// `x86_64-linux-gnu`). Not a dependency of `test`.
    ///
    /// - `b`: the build graph.
    /// - `config`: the build's configuration.
    /// - `options`: the app `ziggui`'s target, optimize mode, SDK and SDL source.
    /// - `filters`: the `-Dtest-filter` filters.
    fn declare(b: *std.Build, config: Config, options: AppOptions, filters: []const []const u8) void {
        const tests = b.addTest(.{
            .name = b.fmt("{s}-sdl-test", .{config.name}),
            .root_module = Modules.runtime(b, options),
            .filters = filters,
        });
        const tests_step = b.step("test-sdl", "Run the SDL runtime's unit tests (compile them only for a foreign -Dtarget)");
        const host = &b.graph.host.result;
        const wanted = &config.target.result;
        if (host.os.tag != wanted.os.tag or host.cpu.arch != wanted.cpu.arch) {
            // Asking for the binary makes the compile generate and link it
            // too; with no one asking, it would only analyze.
            _ = tests.getEmittedBin();
            tests_step.dependOn(&tests.step);
            return;
        }
        const tests_run = b.addRunArtifact(tests);
        // force tests to run on every test run
        tests_run.has_side_effects = true;
        tests_step.dependOn(&tests_run.step);
    }
};

/// The `docs` step: the generated API site, rooted as zigstorage roots its own.
const Docs = struct {
    const Self = @This();

    /// Declares the `docs` step.
    ///
    /// Autodoc roots a module at its `root.zig`, or failing that at the file
    /// named for the module, or failing that at whichever of its files comes
    /// first. ZIGSTYLE names every barrel `module.zig`, so the site starts at
    /// `src/root.zig`, which re-exports the barrel (as zigstorage's does). The
    /// barrel re-exports from the `events`, `task` (zigtask's), `zigrx`, `observable`, `renderer`, `scenes`, `views`, `app`, `charts`, `components` and `window` modules, whose own
    /// barrels autodoc would miss the same way and resolve `views.View`
    /// against an arbitrary file; so the docs build those from a staged
    /// copy of their sources with each barrel also saved as `root.zig`. The
    /// site is then patched to list private declarations too
    /// (`zigbuildx.Docs.includePrivate`, as zigstorage does).
    ///
    /// - `b`: ziggui's build graph.
    /// - `config`: the build's configuration.
    /// - Returns: nothing; propagates macOS SDK resolution failure.
    fn declare(b: *std.Build, config: Config) !void {
        const staged = b.addWriteFiles();
        // zigtask's and zigrx's modules as they are: their docs are their own.
        const task = b.dependency("zigtask", .{ .target = config.target, .optimize = config.optimize }).module("zigtask");
        const rx = b.dependency("zigrx", .{ .target = config.target, .optimize = config.optimize }).module("zigrx");
        const events = b.createModule(.{
            .root_source_file = Self.stage(b, staged, "events"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "task", .module = task },
                .{ .name = "zigrx", .module = rx },
            },
        });
        const observable = b.createModule(.{
            .root_source_file = Self.stage(b, staged, "observable"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "events", .module = events },
                .{ .name = "zigrx", .module = rx },
            },
        });
        const renderer = b.createModule(.{
            .root_source_file = Self.stage(b, staged, "renderer"),
            .target = config.target,
            .optimize = config.optimize,
        });
        Modules.addFonts(b, renderer);
        const scenes = b.createModule(.{
            .root_source_file = Self.stage(b, staged, "scenes"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{.{ .name = "renderer", .module = renderer }},
        });
        const views = b.createModule(.{
            .root_source_file = Self.stage(b, staged, "views"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "events", .module = events },
                .{ .name = "task", .module = task },
                .{ .name = "zigrx", .module = rx },
                .{ .name = "renderer", .module = renderer },
                .{ .name = "scenes", .module = scenes },
            },
        });
        const app_runtime = b.createModule(.{
            .root_source_file = Self.stage(b, staged, "app"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "events", .module = events },
                .{ .name = "views", .module = views },
            },
        });
        const charts = b.createModule(.{
            .root_source_file = Self.stage(b, staged, "charts"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "renderer", .module = renderer },
                .{ .name = "views", .module = views },
            },
        });
        const window = b.createModule(.{
            .root_source_file = Self.stage(b, staged, "window"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "renderer", .module = renderer },
                .{ .name = "views", .module = views },
            },
        });
        const components = b.createModule(.{
            .root_source_file = Self.stage(b, staged, "components"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "renderer", .module = renderer },
                .{ .name = "views", .module = views },
            },
        });
        const root = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = config.target,
            .optimize = config.optimize,
            .imports = &.{
                .{ .name = "events", .module = events },
                .{ .name = "task", .module = task },
                .{ .name = "zigrx", .module = rx },
                .{ .name = "observable", .module = observable },
                .{ .name = "renderer", .module = renderer },
                .{ .name = "scenes", .module = scenes },
                .{ .name = "views", .module = views },
                .{ .name = "app", .module = app_runtime },
                .{ .name = "charts", .module = charts },
                .{ .name = "window", .module = window },
                .{ .name = "components", .module = components },
            },
        });
        root.addOptions("config", Modules.barrelOptions(b, false, false, false));

        const library = b.addLibrary(.{ .name = config.name, .root_module = root, .linkage = .static });
        if (b.graph.host.result.os.tag == .macos) {
            var xcode = try zigbuildx.Xcode.init(b);
            try xcode.resolve();
            xcode.addFrameworkPath(library.root_module);
        }

        const install = b.addInstallDirectory(.{
            .source_dir = zigbuildx.Docs.includePrivate(b, library.getEmittedDocs()),
            .install_dir = .prefix,
            .install_subdir = "docs",
        });
        const step = b.step("docs", "Generate documentation into zig-out/docs");
        step.dependOn(&install.step);
    }

    /// Copies `src/<name>` into `staged` with its barrel also saved as
    /// `<name>/root.zig`, the file autodoc takes as the module's root.
    ///
    /// - `b`: ziggui's build graph.
    /// - `staged`: the docs' staging directory.
    /// - `name`: the module, as `src/` names its directory.
    /// - Returns: the staged `root.zig`.
    fn stage(b: *std.Build, staged: *std.Build.Step.WriteFile, name: []const u8) std.Build.LazyPath {
        _ = staged.addCopyDirectory(b.path(b.fmt("src/{s}", .{name})), name, .{});
        return staged.addCopyFile(b.path(b.fmt("src/{s}/module.zig", .{name})), b.fmt("{s}/root.zig", .{name}));
    }
};

/// Declares the build graph for the ziggui library, gallery, tests, and docs.
///
/// Serves as the entry point the Zig build runner invokes to wire up every
/// build step consumers rely on — `lib`, `test`, and `docs`, plus `gallery`,
/// `run-gallery` and `test-sdl` when ziggui is the root build — and the
/// standard target, optimize, and test-filter options. `test` and the library
/// build on the core `ziggui` and never compile or link SDL; only the gallery
/// executable and `test-sdl` (and an app, through `linkApp`) build and link
/// it. Declaring them fetches the SDL tarball lazily on the first configure.
/// Called once per build invocation.
///
/// - `b`: the build graph the steps and options are registered on.
/// - Returns: nothing on success; propagates errors from version parsing and
///   macOS SDK resolution.
pub fn build(b: *std.Build) !void {
    log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
    const config = Config{
        .name = @tagName(zon.name),
        .gallery_name = @tagName(zon.name) ++ "-gallery",
        .target = b.standardTargetOptions(.{}),
        .optimize = b.standardOptimizeOption(.{}),
        .version = try std.SemanticVersion.parse(zon.version),
        // A dependent asks with `b.dependency("ziggui", .{ ..., .terminal = true })`.
        .terminal = b.option(bool, "terminal", "Build TerminalView over the lazy zigtty dependency (default: only when ziggui is the root build)") orelse (b.dep_prefix.len == 0),
        // Likewise `.markdown = true`.
        .markdown = b.option(bool, "markdown", "Build MarkdownView over the lazy zigmarkgfm dependency (default: only when ziggui is the root build)") orelse (b.dep_prefix.len == 0),
    };

    const test_filter = b.option([]const u8, "test-filter", "Run unit tests that match filter");

    // -------------------------------------------------------------------------
    // Modules

    const modules = Modules.init(b, config);

    // -------------------------------------------------------------------------
    // Library

    const library = b.addLibrary(.{ .name = config.name, .root_module = modules.core, .linkage = .static });

    if (b.graph.host.result.os.tag == .macos) {
        var xcode = try zigbuildx.Xcode.init(b);
        try xcode.resolve();
        xcode.addFrameworkPath(library.root_module);
    }

    const library_install = b.addInstallArtifact(library, .{});
    const library_step = b.step("lib", "Build static library");
    library_step.dependOn(&library_install.step);
    b.getInstallStep().dependOn(&library_install.step);

    // -------------------------------------------------------------------------
    // Gallery
    //
    // The component gallery (`gallery/`). Its views build and test on the
    // core `ziggui`; the executable builds them again on the app `ziggui`,
    // which links SDL3. As for any package depending on ziggui, the
    // executable (and `test-sdl`, beside it) is declared only when ziggui is
    // the root build.

    const gallery_module = b.createModule(.{
        .root_source_file = b.path("gallery/module.zig"),
        .target = config.target,
        .optimize = config.optimize,
        .imports = &.{.{ .name = config.name, .module = modules.core }},
    });
    gallery_module.addOptions("gallery_config", Gallery.configOptions(b, null));
    gallery_module.addAnonymousImport("gallery_icon_png", .{ .root_source_file = b.path("assets/icon/zigz.png") });

    const filters: []const []const u8 = if (test_filter) |filter| b.graph.dupeStrings(&.{filter}) else &.{};
    if (b.dep_prefix.len == 0) try AppSteps.declare(b, config, filters);

    // -------------------------------------------------------------------------
    // Tests
    //
    // One test compile per module: a module's tests run only when it is the
    // test root. None of them links SDL; the SDL runtime's tests are the
    // separate `test-sdl` step (`SdlTests`).

    const tests_step = b.step("test", "Run unit tests");
    // zigtask's tests are zigtask's (`make validate` there).
    const tested = [_]?*std.Build.Module{ modules.events, modules.observable, modules.renderer, modules.scenes, modules.views, modules.app_runtime, modules.charts, modules.components, modules.window, modules.terminal, modules.markdown, modules.core, gallery_module };
    for (tested) |optional| {
        const module = optional orelse continue;
        const tests = b.addTest(.{ .root_module = module, .filters = filters });
        const tests_run = b.addRunArtifact(tests);
        // force tests to run on every test run
        tests_run.has_side_effects = true;
        tests_step.dependOn(&tests_run.step);
    }

    // -------------------------------------------------------------------------
    // Docs

    try Docs.declare(b, config);
}

/// The app `ziggui` for a package that depends on ziggui: the core barrel
/// plus the SDL runtime as `ziggui.sdl` (and `TerminalView` when the
/// dependency was declared with `.terminal = true`). An executable imports it as
/// `ziggui`; the package's tests import `ziggui_dep.module("ziggui")`, the core
/// barrel, also as `ziggui`. Both share ziggui's renderer, scenes, views and
/// charts modules, so their types agree. SDL3 is fetched lazily and built from the release on
/// first use; on that first configure the runtime is returned unlinked and
/// the build reruns once SDL is there. Repeated calls return the same module,
/// so every call must pass the same options, with the target and optimize
/// mode the dependency was declared with: one dependency builds one renderer.
/// A mismatch (target architecture, OS or ABI, optimize mode, `macos_sdk`,
/// `sdl3_prefix`) panics at configure, naming both values.
///
///     const ziggui_dep = b.dependency("ziggui", .{ .target = target, .optimize = optimize });
///     const ziggui_build = @import("ziggui");
///     exe.root_module.addImport("ziggui", ziggui_build.linkApp(ziggui_dep, .{ .target = target, .optimize = optimize }));
///     tests.root_module.addImport("ziggui", ziggui_dep.module("ziggui"));
///
/// - `dependency`: the ziggui dependency, as `b.dependency("ziggui", ...)` returns it.
/// - `options`: the target, optimize mode, SDK and SDL source; pass the target
///   and optimize mode the dependency was declared with.
/// - Returns: the app `ziggui` module.
pub fn linkApp(dependency: *std.Build.Dependency, options: AppOptions) *std.Build.Module {
    return Modules.app(dependency.builder, options);
}
