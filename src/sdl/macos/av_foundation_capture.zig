//! The macOS `CaptureBackend`: AVFoundation's capture devices as
//! `CaptureSource`s, each started as an `AVCaptureSession` whose picture is an
//! `AVCaptureVideoPreviewLayer` in a layer-hosting `NSView` (placed over the
//! window by `NativeView`) and whose sound plays through an
//! `AVCaptureAudioPreviewOutput`. iPhone and iPad screens on USB become
//! sources once CoreMediaIO's screen capture devices are allowed, as
//! QuickTime allows them: they are `.muxed` external devices named as the
//! device. A session starts and stops on a serial dispatch queue, since
//! `startRunning` blocks. macOS only: other targets reach it only behind
//! `os_tag == .macos`.

const std = @import("std");
const log = std.log.scoped(.ziggui_av_foundation_capture);
const mod = @import("module.zig");
const views = @import("views");

/// CoreMediaIO's `CMIOObjectPropertyAddress`: which property of an object.
const CmioPropertyAddress = extern struct {
    const Self = @This();

    /// `mSelector`: the property.
    mSelector: u32,
    /// `mScope`: global.
    mScope: u32,
    /// `mElement`: the main element, 0.
    mElement: u32 = 0,
};

/// CoreMedia's `CMVideoDimensions`.
const VideoDimensions = extern struct {
    const Self = @This();

    /// The width, in pixels.
    width: i32,
    /// The height, in pixels.
    height: i32,
};

/// One `CaptureSession`'s AVFoundation objects, each owned (+1).
const NativeCapture = struct {
    const Self = @This();

    /// The `AVCaptureSession`.
    session: mod.Id,
    /// The `AVCaptureDevice` captured.
    device: mod.Id,
    /// The `AVCaptureDeviceInput` over it.
    input: mod.Id,
    /// The `AVCaptureAudioPreviewOutput` playing its sound, or nil.
    audio: mod.Id,
    /// The `AVCaptureVideoPreviewLayer` drawing its picture.
    preview_layer: mod.Id,
    /// The layer-hosting `NSView` holding the preview layer, for `NativeView`.
    view: mod.Id,
    /// Whether it has run, so stopping after counts as an interruption.
    ran: bool = false,
};

/// AVFoundation's capture, for `CaptureSession` and `CaptureSource`.
pub const AvFoundationCapture = struct {
    const Self = @This();

    /// The capture backend the runtime installs on macOS.
    pub const backend: views.CaptureBackend = .{
        .name = "AVFoundation",
        .list = Self.list,
        .create = Self.create,
        .destroy = Self.destroy,
        .set_muted = Self.setMuted,
        .observe = Self.observe,
        .view = Self.view,
    };

    /// `kCMIOObjectSystemObject`.
    const cmio_system_object: u32 = 1;
    /// `kCMIOHardwarePropertyAllowScreenCaptureDevices` ('yes ').
    const cmio_allow_screen_capture_devices: u32 = 0x79657320;
    /// `kCMIOObjectPropertyScopeGlobal` ('glob').
    const cmio_scope_global: u32 = 0x676c6f62;
    /// `kCMMediaType_Video` ('vide').
    const media_type_video: u32 = 0x76696465;
    /// `AVAuthorizationStatusRestricted`.
    const authorization_restricted: i64 = 1;
    /// `AVAuthorizationStatusDenied`.
    const authorization_denied: i64 = 2;
    /// `AVCaptureDevicePositionUnspecified`.
    const position_unspecified: i64 = 0;
    /// `QOS_CLASS_USER_INITIATED`, for the queue sessions start on.
    const qos_user_initiated: isize = 0x19;

    extern const AVCaptureDeviceTypeExternal: mod.Id;
    extern const AVCaptureDeviceTypeBuiltInWideAngleCamera: mod.Id;
    extern const AVMediaTypeMuxed: mod.Id;
    extern const AVMediaTypeVideo: mod.Id;
    extern const AVLayerVideoGravityResizeAspect: mod.Id;
    extern fn CMIOObjectSetPropertyData(object: u32, address: *const CmioPropertyAddress, qualifier_size: u32, qualifier: ?*const anyopaque, data_size: u32, data: *const anyopaque) i32;
    extern fn CMFormatDescriptionGetMediaType(description: ?*anyopaque) u32;
    extern fn CMVideoFormatDescriptionGetDimensions(description: ?*anyopaque) VideoDimensions;
    extern fn CGColorCreateSRGB(red: f64, green: f64, blue: f64, alpha: f64) ?*anyopaque;
    extern fn CGColorRelease(color: ?*anyopaque) void;
    extern fn dispatch_queue_create(label: [*:0]const u8, attributes: ?*anyopaque) ?*anyopaque;
    extern fn dispatch_async_f(queue: ?*anyopaque, context: ?*anyopaque, work: *const fn (?*anyopaque) callconv(.c) void) void;

    /// The serial queue sessions start and stop on, made on first use.
    var queue: ?*anyopaque = null;
    /// Whether screen capture devices are allowed yet.
    var screens_allowed = false;

    /// Lists the cameras, and with `options.screens` the iPhone and iPad
    /// screens on USB (allowing them first).
    ///
    /// - `allocator`: owns the list and its strings.
    /// - `options`: what to include.
    /// - Returns: the sources; propagates allocation failure.
    pub fn list(allocator: std.mem.Allocator, options: views.CaptureSourceOptions) std.mem.Allocator.Error![]views.CaptureSource {
        if (options.screens) Self.allowScreens();
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);

        const types = [_]mod.Id{ AVCaptureDeviceTypeExternal, AVCaptureDeviceTypeBuiltInWideAngleCamera };
        const type_array = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSArray"), "arrayWithObjects:count:", .{ @as([*]const mod.Id, &types), @as(usize, types.len) });
        const discovery = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("AVCaptureDeviceDiscoverySession"), "discoverySessionWithDeviceTypes:mediaType:position:", .{ type_array, @as(mod.Id, null), position_unspecified });
        const devices = mod.ObjectiveC.send(mod.Id, discovery, "devices", .{});
        const count = mod.ObjectiveC.send(usize, devices, "count", .{});

        var sources: std.ArrayList(views.CaptureSource) = .empty;
        errdefer {
            for (sources.items) |source| {
                allocator.free(source.id);
                allocator.free(source.name);
            }
            sources.deinit(allocator);
        }
        for (0..count) |index| {
            const device = mod.ObjectiveC.send(mod.Id, devices, "objectAtIndex:", .{index});
            const screen = mod.ObjectiveC.send(u8, device, "hasMediaType:", .{AVMediaTypeMuxed}) != 0;
            if (screen and !options.screens) continue;
            const id = try allocator.dupe(u8, mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, device, "uniqueID", .{})));
            errdefer allocator.free(id);
            // A device names itself: shown with any control or reordering
            // character escaped (`DisplayText.cleanName`), so a name cannot
            // disguise which device it is.
            const reported = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, device, "localizedName", .{}));
            const shown = try views.DisplayText.cleanNameAlloc(allocator, reported);
            const name = if (shown.ptr == reported.ptr) try allocator.dupe(u8, reported) else shown;
            errdefer allocator.free(name);
            try sources.append(allocator, .{ .id = id, .name = name, .kind = if (screen) .screen else .camera });
        }
        return sources.toOwnedSlice(allocator);
    }

    /// Starts capturing the device whose unique ID is `id`.
    ///
    /// - `id`: the device's `uniqueID`.
    /// - `audio`: whether its sound plays.
    /// - `failure`: set, on null, to why, for a person (static text).
    /// - Returns: the native session, or null when the device is gone or
    ///   cannot be captured.
    pub fn create(id: [:0]const u8, audio: bool, failure: *[]const u8) ?*anyopaque {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);

        const device = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("AVCaptureDevice"), "deviceWithUniqueID:", .{mod.ObjectiveC.string(id.ptr)});
        if (device == null) {
            failure.* = "The source is not connected.";
            return null;
        }
        var refusal: mod.Id = null;
        const input = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("AVCaptureDeviceInput"), "deviceInputWithDevice:error:", .{ device, &refusal });
        if (input == null) {
            log.warn("cannot capture {s}: {s}", .{ id, mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, refusal, "localizedDescription", .{})) });
            failure.* = "The source cannot be opened: another app may be using it.";
            return null;
        }
        const session = mod.ObjectiveC.new("AVCaptureSession");
        if (session == null or mod.ObjectiveC.send(u8, session, "canAddInput:", .{input}) == 0) {
            mod.ObjectiveC.release(session);
            failure.* = "The system cannot capture this source.";
            return null;
        }
        mod.ObjectiveC.send(void, session, "addInput:", .{input});

        var audio_output: mod.Id = null;
        if (audio) {
            audio_output = mod.ObjectiveC.new("AVCaptureAudioPreviewOutput");
            if (audio_output != null and mod.ObjectiveC.send(u8, session, "canAddOutput:", .{audio_output}) != 0) {
                mod.ObjectiveC.send(void, audio_output, "setVolume:", .{@as(f32, 1)});
                mod.ObjectiveC.send(void, session, "addOutput:", .{audio_output});
            } else {
                mod.ObjectiveC.release(audio_output);
                audio_output = null;
            }
        }

        const layer = mod.ObjectiveC.retain(mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("AVCaptureVideoPreviewLayer"), "layerWithSession:", .{session}));
        mod.ObjectiveC.send(void, layer, "setVideoGravity:", .{AVLayerVideoGravityResizeAspect});
        const black = CGColorCreateSRGB(0, 0, 0, 1);
        mod.ObjectiveC.send(void, layer, "setBackgroundColor:", .{black});
        CGColorRelease(black);
        const allocated = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSView"), "alloc", .{});
        const host = mod.ObjectiveC.send(mod.Id, allocated, "initWithFrame:", .{mod.CGRect{}});
        // Layer-hosting: the layer first, then wanting layers.
        mod.ObjectiveC.send(void, host, "setLayer:", .{layer});
        mod.ObjectiveC.send(void, host, "setWantsLayer:", .{@as(u8, 1)});

        const native = std.heap.c_allocator.create(NativeCapture) catch {
            failure.* = "Out of memory.";
            mod.ObjectiveC.release(host);
            mod.ObjectiveC.release(layer);
            mod.ObjectiveC.release(audio_output);
            mod.ObjectiveC.release(session);
            return null;
        };
        native.* = .{
            .session = session,
            .device = mod.ObjectiveC.retain(device),
            .input = mod.ObjectiveC.retain(input),
            .audio = audio_output,
            .preview_layer = layer,
            .view = host,
        };
        // `startRunning` blocks while the device starts (and macOS asks for
        // camera access the first time): off the UI thread.
        dispatch_async_f(Self.serialQueue(), mod.ObjectiveC.retain(session), Self.startWork);
        return native;
    }

    /// Stops the session off the UI thread, takes the view out of the window
    /// and frees everything.
    ///
    /// - `handle`: the native session.
    pub fn destroy(handle: *anyopaque) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const native: *NativeCapture = @ptrCast(@alignCast(handle));
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        // Out of its container: the native host drops it (`.gone`).
        mod.ObjectiveC.send(void, native.view, "removeFromSuperview", .{});
        mod.ObjectiveC.send(void, native.preview_layer, "setSession:", .{@as(mod.Id, null)});
        // The queue's stop takes over this reference.
        dispatch_async_f(Self.serialQueue(), native.session, Self.stopWork);
        mod.ObjectiveC.release(native.view);
        mod.ObjectiveC.release(native.preview_layer);
        mod.ObjectiveC.release(native.audio);
        mod.ObjectiveC.release(native.input);
        mod.ObjectiveC.release(native.device);
        std.heap.c_allocator.destroy(native);
    }

    /// Mutes or unmutes the sound (the audio preview's volume).
    ///
    /// - `handle`: the native session.
    /// - `muted`: whether it is muted.
    pub fn setMuted(handle: *anyopaque, muted: bool) void {
        const native: *NativeCapture = @ptrCast(@alignCast(handle));
        mod.ObjectiveC.send(void, native.audio, "setVolume:", .{@as(f32, if (muted) 0 else 1)});
    }

    /// Samples the session: camera access, the device's connection, whether
    /// it runs, and the picture's size from its video port.
    ///
    /// - `handle`: the native session.
    /// - Returns: the sample.
    pub fn observe(handle: *anyopaque) views.CaptureObservation {
        const native: *NativeCapture = @ptrCast(@alignCast(handle));
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);

        const status = mod.ObjectiveC.send(i64, mod.ObjectiveC.class("AVCaptureDevice"), "authorizationStatusForMediaType:", .{AVMediaTypeVideo});
        if (status == authorization_denied or status == authorization_restricted) return .{ .state = .permissionDenied };
        if (mod.ObjectiveC.send(u8, native.device, "isConnected", .{}) == 0) {
            return .{ .state = if (native.ran) .interrupted else .failed, .failure = "The source was disconnected." };
        }
        if (mod.ObjectiveC.send(u8, native.session, "isRunning", .{}) == 0) {
            return .{ .state = if (native.ran) .interrupted else .starting };
        }
        native.ran = true;
        const size = Self.pictureSize(native.input);
        return .{ .state = .running, .width = @intCast(@max(0, size.width)), .height = @intCast(@max(0, size.height)) };
    }

    /// The layer-hosting view holding the picture.
    ///
    /// - `handle`: the native session.
    /// - Returns: the `NSView`.
    pub fn view(handle: *anyopaque) ?*anyopaque {
        const native: *NativeCapture = @ptrCast(@alignCast(handle));
        return native.view;
    }

    /// Allows CoreMediaIO's screen capture devices for the process, once.
    fn allowScreens() void {
        if (screens_allowed) return;
        const address = CmioPropertyAddress{ .mSelector = cmio_allow_screen_capture_devices, .mScope = cmio_scope_global };
        const allow: u32 = 1;
        const status = CMIOObjectSetPropertyData(cmio_system_object, &address, 0, null, @sizeOf(u32), &allow);
        if (status != 0) {
            log.warn("CoreMediaIO refused screen capture devices [{d}]", .{status});
            return;
        }
        screens_allowed = true;
    }

    /// The picture's size, from the input's video port; 0×0 before its first frame.
    ///
    /// - `input`: the session's device input.
    /// - Returns: the size, in pixels.
    fn pictureSize(input: mod.Id) VideoDimensions {
        const ports = mod.ObjectiveC.send(mod.Id, input, "ports", .{});
        const count = mod.ObjectiveC.send(usize, ports, "count", .{});
        for (0..count) |index| {
            const port = mod.ObjectiveC.send(mod.Id, ports, "objectAtIndex:", .{index});
            const description = mod.ObjectiveC.send(?*anyopaque, port, "formatDescription", .{}) orelse continue;
            if (CMFormatDescriptionGetMediaType(description) != media_type_video) continue;
            return CMVideoFormatDescriptionGetDimensions(description);
        }
        return VideoDimensions{ .width = 0, .height = 0 };
    }

    /// The serial queue sessions start and stop on, so a stop never
    /// overtakes its start; made the first time it is asked for.
    ///
    /// - Returns: the queue.
    fn serialQueue() ?*anyopaque {
        if (queue == null) queue = dispatch_queue_create("com.ziggui.capture", null);
        return queue;
    }

    /// On the queue: starts a session, then lets go of the reference `create` gave it.
    ///
    /// - `context`: the `AVCaptureSession`.
    fn startWork(context: ?*anyopaque) callconv(.c) void {
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        mod.ObjectiveC.send(void, context, "startRunning", .{});
        mod.ObjectiveC.release(context);
        // Running (or refused): the sessions followed sample it at the next pass.
        views.CaptureSession.noteChanged();
    }

    /// On the queue: stops a session and releases it.
    ///
    /// - `context`: the `AVCaptureSession`, whose reference `destroy` handed over.
    fn stopWork(context: ?*anyopaque) callconv(.c) void {
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        mod.ObjectiveC.send(void, context, "stopRunning", .{});
        mod.ObjectiveC.release(context);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    // The backend talks to the real AVFoundation and CoreMediaIO, which no
    // test touches (the cameras, the screens on USB, the permission prompt):
    // `CaptureSession`'s tests drive a fake, and the gallery's capture card
    // tries this one by hand.
    std.testing.refAllDecls(@This());
}
