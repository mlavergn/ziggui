//! Paints a laid-out view tree: co-walks the views with their layout frames,
//! applying modifiers and dispatching each kind to its painter.

const std = @import("std");
const log = std.log.scoped(.ziggui_view_painter);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// Where a dashed stroke is along its dash pattern: in a dash or a gap, and
/// how much of it is left.
const DashPhase = struct {
    const Self = @This();

    /// In a dash (drawn), else in a gap.
    drawing: bool = true,
    /// What is left of the dash or gap, in points.
    left: f32,

    /// Moves along a stretch drawn in pieces: what is left shrinks, and the
    /// next dash or gap starts when it runs out.
    ///
    /// - `self`: the phase.
    /// - `step`: how far, no further than `left`.
    /// - `lengths`: the dash and gap lengths.
    fn consume(self: *Self, step: f32, lengths: [2]f32) void {
        self.left -= step;
        if (self.left <= 0.0001) self.flip(lengths);
    }

    /// Moves along a stretch at once, drawing nothing (out of sight): whole
    /// periods are skipped, not walked.
    ///
    /// - `self`: the phase.
    /// - `distance`: how far.
    /// - `lengths`: the dash and gap lengths.
    fn advance(self: *Self, distance: f32, lengths: [2]f32) void {
        if (!(distance > 0)) return;
        if (distance < self.left) {
            self.left -= distance;
            return;
        }
        var rest = distance - self.left;
        self.flip(lengths);
        rest = @mod(rest, lengths[0] + lengths[1]);
        // Less than a period is left: at most a dash and a gap to pass.
        while (rest >= self.left) {
            rest -= self.left;
            self.flip(lengths);
        }
        self.left -= rest;
    }

    /// Starts the next dash or gap.
    ///
    /// - `self`: the phase.
    /// - `lengths`: the dash and gap lengths.
    fn flip(self: *Self, lengths: [2]f32) void {
        self.drawing = !self.drawing;
        self.left = if (self.drawing) lengths[0] else lengths[1];
    }
};

/// A drag's preview painted over the rest of the window (`Modifiers.drag_preview`),
/// waiting for `ViewRenderer.render` to paint it after everything else.
pub const DragPreview = struct {
    const Self = @This();

    /// The view.
    view: mod.View,
    /// Where it is laid out: its own size, centred on the view it previews.
    rect: renderer.Rect,
    /// The context it inherited, its viewport cut removed, so it shows whole.
    context: mod.Context,
};

/// Paints views into a display list, registering their input regions, overlay
/// requests and accessibility nodes in the context's sinks.
pub const ViewPainter = struct {
    const Self = @This();

    /// How far a stack's children may reach past its main axis, in points, before it scrolls: float rounding, not overflow.
    const overflow_slack: f32 = 0.5;

    /// Paints `view` and its subtree into the frames `layout` arranged.
    ///
    /// - `context`: the context the view inherits.
    /// - `view`: the view.
    /// - `layout`: its arranged frames.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    pub fn paint(context: *const mod.Context, view: mod.View, layout: renderer.LayoutResult, display_list: *renderer.DisplayList) std.mem.Allocator.Error!void {
        // `.offset()`: the subtree paints, and registers its input, moved; its
        // layout (and so its siblings') is as it was arranged.
        if (view.modifiers.offset.x != 0 or view.modifiers.offset.y != 0) {
            var moved = view;
            moved.modifiers.offset = .{};
            return Self.paint(context, moved, try layout.offsetBy(context.arena, view.modifiers.offset.x, view.modifiers.offset.y), display_list);
        }
        const outer = layout.frame;
        if (view.modifiers.reveal_on_hover and !context.in_hover_scope) return;
        if (view.modifiers.conceal_on_hover and context.in_hover_scope) return;
        // Scrolled out of view: nothing of it can show (a long transcript paints
        // only the screenful it shows). A view that presents an overlay still
        // paints, so the overlay request is not lost.
        // Out of sight it paints nothing, unless it presents an overlay, is the
        // row a list scrolls to, or carries a drag preview, which follows the
        // pointer wherever its view has scrolled.
        if (context.visible) |visible| if (!outer.intersects(visible) and view.modifiers.overlay.len == 0 and !view.modifiers.scroll_target and view.modifiers.drag_preview == null) return;
        if (view.modifiers.scroll_target) if (context.scroll_target) |sink| {
            sink.* = outer;
        };

        // Resolve inherited environment for this subtree.
        var child_context = context.*;
        child_context.opacity = context.opacity * view.modifiers.opacity;
        if (view.modifiers.disabled) child_context.disabled = true;
        if (view.modifiers.foreground) |foreground| child_context.foreground = foreground;
        // The tint is this view's own `.foregroundStyle()`, never an ancestor's, so
        // a color set on a pane or a row leaves its plain buttons as they are.
        child_context.tint = view.modifiers.foreground;
        // A row lit under the pointer (a `MenuItem`) disabled itself draws its
        // text in the disabled label color, as a menu greys a disabled entry.
        if (view.modifiers.disabled and view.modifiers.hover_fill != null and view.modifiers.foreground == null) child_context.foreground = child_context.theme.colors.disabledLabel();
        child_context.applyFontModifiers(view);
        child_context.applyEnvironment(view);
        // A form's label column, for content laid out again as it paints (a
        // scroll view's), which lowering's own context never reaches.
        if (view.modifiers.form_columns) child_context.form_label_width = mod.ViewLowering.widestFormLabel(&child_context, view);
        // An accessibility-hidden view drops itself and its whole subtree from the
        // a11y tree by clearing the sink for this branch.
        if (view.modifiers.a11y_hidden) child_context.a11y = null;
        if (view.modifiers.hover_scope) child_context.in_hover_scope = if (context.hover_point) |point| outer.contains(point) else false;

        const opacity = child_context.opacity;

        // Liquid Glass surface (behind any background fill): a capsule unless the
        // view set an explicit corner radius, squared off in a chiseled theme as a
        // background is. Themes without a glass identity fall back to a
        // translucent track fill with a hairline ring.
        if (view.modifiers.glass_effect) {
            const glass_radius = child_context.theme.metrics.radius(if (view.modifiers.corner_radius > 0) view.modifiers.corner_radius else outer.height / 2);
            const surface = child_context.surface(display_list);
            if (child_context.theme.painter.glass_surface) |glass_surface| {
                try glass_surface(surface, outer, glass_radius);
            } else {
                try surface.fill(outer, glass_radius, child_context.theme.colors.control_track);
                try surface.stroke(outer, glass_radius, child_context.theme.metrics.hairline, child_context.theme.colors.control_border);
            }
        }

        // Background fill (behind content, spanning the padded frame). A
        // `TextEditor` with its own chrome takes a color as its field's ground instead.
        const editor_ground = view.kind == .textEditor and child_context.text_editor_style != .plain and view.modifiers.background != null and view.modifiers.background.? == .color;
        if (view.modifiers.background) |fill| if (!editor_ground) try Self.paintFill(display_list, outer, child_context.theme.metrics.radius(view.modifiers.corner_radius), fill, opacity, &child_context.theme.colors);

        // Hover highlight: painted over the background while the cursor is inside
        // this view (and it isn't disabled). Cheap point-in-rect test per frame.
        if (view.modifiers.hover_fill) |hover_color| {
            if (!child_context.disabled) {
                if (context.hover_point) |point| {
                    if (outer.contains(point))
                        try Self.paintFill(display_list, outer, child_context.theme.metrics.radius(view.modifiers.corner_radius), .{ .color = hover_color }, opacity, &child_context.theme.colors);
                }
            }
        }

        // Descend through the layout wrappers introduced by padding/frame.
        var content_layout = layout;
        if (view.modifiers.fixed_width) content_layout = content_layout.children[0];
        if (view.modifiers.frame != null) content_layout = content_layout.children[0];
        if (view.modifiers.padding != null) content_layout = content_layout.children[0];
        // A form label's column frame, innermost (`ViewLowering.buildNode`).
        if (view.modifiers.form_label) content_layout = content_layout.children[0];

        // The view's own tap region goes in BEFORE its content: regions are tested
        // last-registered first, so a button inside a tappable row must win.
        if (view.modifiers.on_secondary) |callback| {
            try context.hit_regions.append(context.arena, .{ .rect = outer, .action = .{ .secondary = callback }, .disabled = child_context.disabled, .pointer_style = view.modifiers.pointer_style });
        }
        if (view.modifiers.on_tap) |callback| {
            try context.hit_regions.append(context.arena, .{ .rect = outer, .action = .{ .callback = callback }, .disabled = child_context.disabled, .id = view.modifiers.id, .pointer_style = view.modifiers.pointer_style });
        }
        if (view.modifiers.on_drag) |drag_callback| {
            try context.hit_regions.append(context.arena, .{ .rect = outer, .action = .{ .drag = drag_callback }, .disabled = child_context.disabled, .pointer_style = view.modifiers.pointer_style });
        }
        // The hover hint: the innermost hinted view under the pointer, and on screen, offers its text.
        if (view.modifiers.help.len > 0) if (context.hover_point) |point| {
            const on_screen = if (context.visible) |visible| visible.contains(point) else true;
            if (on_screen and outer.contains(point)) views.HelpTip.shared().offer(view.modifiers.help, outer);
        };
        if (view.modifiers.on_hover) |hover_callback| if (context.hover_regions) |list| {
            try list.append(context.arena, .{ .rect = outer, .callback = hover_callback, .disabled = child_context.disabled });
        };
        if (view.modifiers.popover_passthrough) if (context.passthrough) |list| try list.append(context.arena, outer);
        if (view.modifiers.modal_passthrough) if (context.modal_passthrough) |list| try list.append(context.arena, outer);
        // Keyboard focus: the view's region goes in before its content's, a parent before what it holds.
        const focus_ring = try Self.registerFocus(context, &child_context, view, outer);

        // `.clipped()`: content (not the background or border) is cut to the
        // frame, anything wholly outside it skips painting, and its input regions
        // are cut to the frame too.
        const marks = context.markInput();
        if (view.modifiers.clipped) {
            try display_list.pushClip(outer, view.modifiers.corner_radius);
            child_context.visible = if (context.visible) |visible| (visible.intersection(outer) orelse renderer.Rect{}) else outer;
        }
        try Self.paintContent(&child_context, view, content_layout, display_list);
        if (view.modifiers.clipped) {
            try display_list.popClip();
            context.clipInput(marks, outer);
        }

        // `.overlayFill()`: a veil over the content, under the border.
        if (view.modifiers.overlay_fill) |veil| try Self.paintFill(display_list, outer, child_context.theme.metrics.radius(view.modifiers.corner_radius), .{ .color = veil }, opacity, &child_context.theme.colors);
        // A drag preview: painted after the rest of the window, so nothing
        // painted after this view covers it; without a sink it is not drawn.
        if (view.modifiers.drag_preview) |copy| if (context.drag_previews) |sink| {
            const size = try mod.ViewRenderer.measure(&child_context, copy.*, .unspecified);
            const rect = renderer.Rect{ .x = outer.x + (outer.width - size.width) / 2, .y = outer.y + (outer.height - size.height) / 2, .width = size.width, .height = size.height };
            try sink.append(context.arena, .{ .view = copy.*, .rect = rect, .context = try Self.previewContext(&child_context) });
        };

        // Border (in front of content).
        if (view.modifiers.border_color) |border_color| {
            if (view.modifiers.border_dash) |dash| {
                try Self.strokeDashed(display_list, outer, view.modifiers.corner_radius, view.modifiers.border_width, border_color.multiplyAlpha(opacity), dash, context.visible);
            } else if (child_context.theme.metrics.chiseled) {
                try child_context.surface(display_list).bevel(outer, false);
            } else try display_list.strokeRoundedRect(outer, view.modifiers.corner_radius, view.modifiers.border_width, border_color.multiplyAlpha(opacity));
        }
        if (focus_ring) try child_context.drawFocusRing(display_list, outer, view.modifiers.corner_radius);

        // A presented overlay is not drawn inline — it is enqueued for the drain
        // pass in `ViewRenderer.render`, anchored to this view's frame. A view can
        // carry several (e.g. both `.sheet` and `.alert`); each is enqueued when its
        // binding is on.
        if (context.overlays) |overlays| {
            for (view.modifiers.overlay) |overlay| {
                if (overlay.presented.get()) {
                    try overlays.append(context.arena, .{
                        .content = overlay.content.*,
                        .style = overlay.style,
                        .anchor = outer,
                        .dismiss = overlay.presented,
                    });
                }
            }
        }
    }

    /// Paints a view's content (its modifiers already applied).
    ///
    /// - `context`: the context, the view's environment applied.
    /// - `view`: the view.
    /// - `content_layout`: its content's arranged frames.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    pub fn paintContent(context: *const mod.Context, view: mod.View, content_layout: renderer.LayoutResult, display_list: *renderer.DisplayList) std.mem.Allocator.Error!void {
        const opacity = context.opacity;
        const rect = content_layout.frame;
        switch (view.kind) {
            .empty, .spacer => {},
            .divider, .verticalDivider => try display_list.fillRect(rect, context.theme.colors.separator.multiplyAlpha(opacity)),
            .text => |text| {
                const pixel_size = context.resolvedFontSize(view);
                const string = switch (view.modifiers.truncation_mode) {
                    .tail => try context.truncateToWidth(text.string, pixel_size, rect.width),
                    .middle => try context.truncateMiddleToWidth(text.string, pixel_size, rect.width),
                    .head => try context.truncateHeadToWidth(text.string, pixel_size, rect.width),
                };
                context.drawText(display_list, string, pixel_size, context.foreground.multiplyAlpha(opacity), rect.origin()) catch |err| log.debug("text not drawn [{t}]", .{err});
                // Accessibility always exposes the full, untruncated string.
                try context.emitAccessibility(view, rect, .staticText, text.string, "");
            },
            .richText => |rich| mod.TextViewPainter.paintRichText(context, view, rich, rect, display_list) catch |err| log.debug("rich text not drawn [{t}]", .{err}),
            .wrappedText => |wrapped| {
                mod.TextViewPainter.paintWrappedText(context, view, wrapped, rect, display_list) catch |err| log.debug("wrapped text not drawn [{t}]", .{err});
                try context.emitAccessibility(view, rect, .staticText, wrapped.string, "");
            },
            .shape => |shape| try Self.paintShape(context, shape, rect, opacity, display_list),
            .canvas => |drawn| {
                var graphics = views.GraphicsContext{ .context = context, .display_list = display_list };
                try drawn.draw(drawn.context, &graphics, rect);
                // A canvas is an image to accessibility once it is named, as a
                // SwiftUI `Canvas` given an `accessibilityLabel` is.
                if (view.modifiers.a11y_label != null or view.modifiers.a11y_identifier.len > 0) try context.emitAccessibility(view, rect, .image, "", "");
            },
            .button => |button| {
                try mod.ControlPainter.paintButton(context, button, rect, display_list);
                try context.emitAccessibility(view, rect, .button, button.label, "");
            },
            .toggle => |toggle| {
                try mod.ControlPainter.paintToggle(context, toggle, rect, display_list);
                try context.emitAccessibility(view, rect, .toggle, toggle.label, if (toggle.value.get()) "on" else "off");
            },
            .slider => |slider| {
                try mod.ControlPainter.paintSlider(context, slider, rect, display_list);
                // The value is formatted only for an accessibility pass, not every paint.
                if (context.a11y != null) {
                    const value = try context.arena.print("{d:.2}", .{slider.value.get()});
                    try context.emitAccessibility(view, rect, .slider, "", value);
                }
            },
            .stepper => |stepper| try mod.ControlPainter.paintStepper(context, stepper, rect, display_list),
            .progress => |progress| try mod.ControlPainter.paintProgress(context, progress, rect, display_list),
            .image => |image| {
                const target = if (view.modifiers.scaled_to_fit) rect.aspectFit(image.image.width, image.image.height) else rect;
                try display_list.drawImage(target, image.image);
                try context.emitAccessibility(view, rect, .image, "", "");
            },
            .icon => |icon| {
                try mod.ControlPainter.paintIcon(context, icon, rect, display_list);
                try context.emitAccessibility(view, rect, .image, "", "");
            },
            .iconButton => |icon_button| {
                try mod.ControlPainter.paintIconButton(context, icon_button, rect, display_list);
                try context.emitAccessibility(view, rect, .button, "", "");
            },
            .label => |label| {
                try mod.ControlPainter.paintLabel(context, label, view, rect, display_list);
                try context.emitAccessibility(view, rect, .staticText, label.title, "");
            },
            .scroll => |scroll| try Self.paintScroll(context, scroll, rect, display_list),
            .scrollState => |scroll| try Self.paintScrollState(context, scroll, rect, display_list),
            .geometry => |geometry| try Self.paintGeometry(context, geometry, rect, display_list),
            .videoPlayer => |video| try Self.paintVideoPlayer(context, view, video, rect, display_list),
            .nativeView => |native| try Self.paintNativeView(context, view, native, rect, display_list),
            .sceneView => |scene_view| try Self.paintSceneView(context, view, scene_view, rect, display_list),
            .textField => |field| {
                try mod.TextViewPainter.paintTextField(context, view, field, rect, display_list);
                // The buffer is copied only for an accessibility pass, not every paint.
                if (context.a11y != null) {
                    // A secure field's value is never exposed.
                    const value = if (field.state.secure) "" else try context.arena.dupe(u8, field.state.text());
                    try context.emitAccessibility(view, rect, .textField, field.placeholder, value);
                }
            },
            .textEditor => |editor| {
                try mod.TextViewPainter.paintTextEditor(context, view, editor, rect, display_list);
                if (context.a11y != null) {
                    const value = try context.arena.dupe(u8, editor.state.text());
                    try context.emitAccessibility(view, rect, .textField, "", value);
                }
            },
            .picker => |picker| switch (context.resolvedPickerStyle()) {
                .menu => {
                    // A pop-up button: the chosen option its value, the
                    // prompt its label while unnamed, as a field's placeholder.
                    try context.emitAccessibility(view, rect, .popUpButton, picker.prompt, picker.chosenTitle() orelse "");
                    try mod.ControlPainter.paintMenuPicker(context, picker, rect, display_list);
                },
                else => {
                    // The group first: the painter emits its segments after it.
                    try context.emitAccessibility(view, rect, .radioGroup, "", picker.chosenTitle() orelse "");
                    try mod.ControlPainter.paintPicker(context, picker, rect, display_list);
                },
            },
            .stack => |stack| {
                if (Self.stackExtent(stack.direction, content_layout) > Self.stackLength(stack.direction, rect) + overflow_slack) return Self.paintScrollingStack(context, stack, content_layout, display_list);
                for (stack.children, 0..) |child, index| {
                    try Self.paint(context, child, content_layout.children[index], display_list);
                }
            },
            .group => |group| {
                for (group, 0..) |child, index| {
                    try Self.paint(context, child, content_layout.children[index], display_list);
                }
            },
        }
    }

    /// Fills a rounded rect with a color, a gradient or a material.
    ///
    /// - `display_list`: where it is painted.
    /// - `rect`: the rect.
    /// - `radius`: its corner radius.
    /// - `fill`: what fills it.
    /// - `opacity`: the inherited opacity.
    /// - `palette`: the theme's colors (a material's glass tint).
    /// - Returns: nothing; propagates allocation failure.
    pub fn paintFill(display_list: *renderer.DisplayList, rect: renderer.Rect, radius: f32, fill: views.Fill, opacity: f32, palette: *const renderer.Palette) !void {
        switch (fill) {
            .color => |color| try display_list.fillRoundedRect(rect, radius, color.multiplyAlpha(opacity)),
            .linearGradient => |gradient| {
                // gradient.start/end are unit points (0..1); resolve to the rect.
                const start = renderer.Point{ .x = rect.x + gradient.start.x * rect.width, .y = rect.y + gradient.start.y * rect.height };
                const end = renderer.Point{ .x = rect.x + gradient.end.x * rect.width, .y = rect.y + gradient.end.y * rect.height };
                try display_list.push(.{ .linearGradient = .{
                    .rect = rect,
                    .radius = radius,
                    .start = start,
                    .end = end,
                    .start_color = gradient.start_color.multiplyAlpha(opacity),
                    .end_color = gradient.end_color.multiplyAlpha(opacity),
                } });
            },
            .material => |material| {
                const specification = material.specification();
                // The frost tint comes from the active theme's (scheme-correct) glass
                // role, scaled per material level.
                const tint = palette.glass.multiplyAlpha(specification.alpha_scale);
                try display_list.blurRect(rect, radius, specification.sigma, tint.multiplyAlpha(opacity));
            },
        }
    }

    /// Registers a view's focus region, when it takes part in keyboard focus
    /// (`FocusModifiers.registers`), and sets its subtree's focus
    /// environment: the region around it, whether it is the focused view,
    /// and its focus effect. Keeps a `.focused` binding level
    /// (`Focus.keepBinding`).
    ///
    /// - `context`: the context the view inherits.
    /// - `child_context`: its subtree's context, changed in place.
    /// - `view`: the view.
    /// - `outer`: its frame.
    /// - Returns: whether it draws a focus ring; propagates allocation failure.
    fn registerFocus(context: *const mod.Context, child_context: *mod.Context, view: mod.View, outer: renderer.Rect) std.mem.Allocator.Error!bool {
        const focus = view.modifiers.focus orelse return false;
        if (focus.effect_disabled) |off| child_context.focus_effect_disabled = off;
        if (!focus.registers()) return false;
        const list = context.focus_regions orelse return false;
        const window = mod.BuildScope.shared().window;
        const region: views.FocusRegion = .{
            .rect = outer,
            .id = view.modifiers.id orelse Self.placeId(list.items, context.focus_parent, window),
            .parent = context.focus_parent,
            .window = window,
            .focusable = focus.focusable,
            .interactions = focus.interactions,
            .disabled = child_context.disabled,
            .hit_mark = context.hit_regions.items.len,
            .binding = focus.binding,
            .on_key_press = focus.on_key_press,
            .control_key_press = focus.control_key_press,
            .on_move_command = focus.on_move_command,
            .on_exit_command = focus.on_exit_command,
        };
        try list.append(context.arena, region);
        const shared = views.Focus.shared();
        shared.keepBinding(region);
        child_context.focus_parent = region.id;
        if (!focus.focusable) return false;
        // Only the focused view is active: a focusable view inside it is not.
        child_context.is_focused = shared.isFocusedView(region.id, window);
        child_context.focus_by_keyboard = child_context.is_focused and shared.focusedView().?.by_keyboard;
        return child_context.is_focused and !child_context.focus_effect_disabled and (focus.interactions.takesPress() or child_context.focus_by_keyboard);
    }

    /// A focus region's identity when its view names none (`.id`): its place
    /// among the regions under the same parent, so it holds while the frame
    /// keeps its shape.
    ///
    /// - `regions`: the regions registered so far this frame.
    /// - `parent`: the region around it, by `id`, or null at the top.
    /// - `window`: its window.
    /// - Returns: the identity.
    fn placeId(regions: []const views.FocusRegion, parent: ?u64, window: u32) u64 {
        var ordinal: u64 = 0;
        for (regions) |region| {
            if (region.window == window and std.meta.eql(region.parent, parent)) ordinal += 1;
        }
        var hasher = std.hash.Wyhash.init(0xf0c5);
        const parent_id: u64 = parent orelse 0;
        hasher.update(std.mem.asBytes(&parent_id));
        hasher.update(std.mem.asBytes(&ordinal));
        hasher.update(std.mem.asBytes(&window));
        return hasher.final();
    }

    /// Strokes a rounded rect's outline, inset by half the width so it stays inside, in dashes: the outline is
    /// walked as a polyline (each corner in eight steps) and drawn while in a dash, skipped while in a gap. Only
    /// the dashes that reach `visible` are drawn, and the stretches outside it are stepped over at once, so a long
    /// outline mostly out of sight costs only what shows. A rect, radius, width or dash that is not finite, or a
    /// dash that is not positive, draws nothing.
    ///
    /// - `display_list`: what it draws into.
    /// - `rect`: the rect.
    /// - `radius`: its corner radius.
    /// - `width`: the stroke's width.
    /// - `color`: the stroke's color.
    /// - `dash`: the dash and gap lengths.
    /// - `visible`: the part of the canvas in sight (`Context.visible`); null for all of it.
    /// - Returns: nothing; propagates allocation failure.
    fn strokeDashed(display_list: *renderer.DisplayList, rect: renderer.Rect, radius: f32, width: f32, color: renderer.Color, dash: [2]f32, visible: ?renderer.Rect) std.mem.Allocator.Error!void {
        const values = [_]f32{ rect.x, rect.y, rect.width, rect.height, radius, width, dash[0], dash[1] };
        for (values) |value| if (!std.math.isFinite(value)) return;
        // At least half a point each: a dash or gap of nothing would never move along the outline.
        if (dash[0] <= 0 or width <= 0) return;
        const lengths = [2]f32{ @max(dash[0], 0.5), @max(dash[1], 0.5) };
        // A dash reaches the canvas within half a stroke of its line.
        const sight: ?renderer.Rect = if (visible) |shown| shown.insetBy(-width, -width) else null;
        if (sight) |shown| if (!shown.intersects(rect.insetBy(-width, -width))) return;
        const points = Self.outline(rect, radius, width);
        var phase: DashPhase = .{ .left = lengths[0] };
        for (points[0 .. points.len - 1], points[1..]) |from, to| {
            const length = std.math.hypot(to.x - from.x, to.y - from.y);
            if (!(length > 0)) continue;
            // The part of the segment in sight, as fractions of it; the rest is only walked past.
            const span = if (sight) |shown| Self.clipSegment(from, to, shown) orelse {
                phase.advance(length, lengths);
                continue;
            } else [2]f32{ 0, 1 };
            phase.advance(span[0] * length, lengths);
            var start = if (span[0] == 0) from else Self.along(from, to, span[0]);
            const target = if (span[1] == 1) to else Self.along(from, to, span[1]);
            var remaining = (span[1] - span[0]) * length;
            while (remaining > 0) {
                const step = @min(phase.left, remaining);
                const end = Self.along(start, target, step / remaining);
                if (phase.drawing) try display_list.line(start, end, width, color);
                start = end;
                remaining -= step;
                phase.consume(step, lengths);
            }
            phase.advance((1 - span[1]) * length, lengths);
        }
    }

    /// The point a fraction of the way from one point to another.
    ///
    /// - `from`: where it starts.
    /// - `to`: where it ends.
    /// - `fraction`: how far along, 0 at `from`, 1 at `to`.
    /// - Returns: the point.
    fn along(from: renderer.Point, to: renderer.Point, fraction: f32) renderer.Point {
        return .{ .x = from.x + (to.x - from.x) * fraction, .y = from.y + (to.y - from.y) * fraction };
    }

    /// The part of the segment from `from` to `to` inside `bounds`, as the
    /// fractions of it where it enters and leaves (Liang-Barsky).
    ///
    /// - `from`: the segment's start.
    /// - `to`: its end.
    /// - `bounds`: the rect.
    /// - Returns: the entering and leaving fractions, or null when no part is inside.
    fn clipSegment(from: renderer.Point, to: renderer.Point, bounds: renderer.Rect) ?[2]f32 {
        const delta_x = to.x - from.x;
        const delta_y = to.y - from.y;
        var enter: f32 = 0;
        var leave: f32 = 1;
        const edges = [4][2]f32{
            .{ -delta_x, from.x - bounds.minX() },
            .{ delta_x, bounds.maxX() - from.x },
            .{ -delta_y, from.y - bounds.minY() },
            .{ delta_y, bounds.maxY() - from.y },
        };
        for (edges) |edge| {
            if (edge[0] == 0) {
                if (edge[1] < 0) return null;
                continue;
            }
            const crossing = edge[1] / edge[0];
            if (edge[0] < 0) enter = @max(enter, crossing) else leave = @min(leave, crossing);
            if (enter > leave) return null;
        }
        return .{ enter, leave };
    }

    /// A rounded rect's outline as a closed polyline, inset by half a stroke's width: each corner in eight steps.
    ///
    /// - `rect`: the rect.
    /// - `radius`: its corner radius.
    /// - `width`: the stroke's width.
    /// - Returns: the points, the first repeated at the end.
    fn outline(rect: renderer.Rect, radius: f32, width: f32) [37]renderer.Point {
        const inset = width / 2;
        const left = rect.x + inset;
        const top = rect.y + inset;
        const right = rect.x + rect.width - inset;
        const bottom = rect.y + rect.height - inset;
        const corner_radius = @max(0, @min(radius - inset, @min(right - left, bottom - top) / 2));
        const centers = [4]renderer.Point{ .{ .x = right - corner_radius, .y = top + corner_radius }, .{ .x = right - corner_radius, .y = bottom - corner_radius }, .{ .x = left + corner_radius, .y = bottom - corner_radius }, .{ .x = left + corner_radius, .y = top + corner_radius } };
        var points: [37]renderer.Point = undefined;
        var at: usize = 0;
        // Clockwise from the top edge's end: each corner sweeps a quarter turn, from -90° on.
        for (centers, 0..) |center, corner| {
            for (0..9) |step| {
                const angle = (@as(f32, @floatFromInt(corner)) - 1 + @as(f32, @floatFromInt(step)) / 8) * std.math.pi / 2;
                points[at] = .{ .x = center.x + corner_radius * @cos(angle), .y = center.y + corner_radius * @sin(angle) };
                at += 1;
            }
        }
        points[at] = points[0];
        return points;
    }

    /// Paints a filled shape.
    ///
    /// - `context`: the context.
    /// - `shape`: the shape.
    /// - `rect`: its frame.
    /// - `opacity`: the inherited opacity.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    fn paintShape(context: *const mod.Context, shape: mod.ShapeData, rect: renderer.Rect, opacity: f32, display_list: *renderer.DisplayList) !void {
        const palette = &context.theme.colors;
        switch (shape.shape) {
            .rect => try Self.paintFill(display_list, rect, 0, shape.fill, opacity, palette),
            .roundedRect => try Self.paintFill(display_list, rect, context.theme.metrics.radius(shape.corner_radius), shape.fill, opacity, palette),
            .capsule => try Self.paintFill(display_list, rect, @min(rect.width, rect.height) / 2, shape.fill, opacity, palette),
            .ellipse => try Self.paintFill(display_list, rect, @min(rect.width, rect.height) / 2, shape.fill, opacity, palette),
            .circle => {
                const radius = @min(rect.width, rect.height) / 2;
                const square = renderer.Rect{ .x = rect.midX() - radius, .y = rect.midY() - radius, .width = 2 * radius, .height = 2 * radius };
                try Self.paintFill(display_list, square, radius, shape.fill, opacity, palette);
            },
        }
    }

    /// Paints a stack whose children's minimums run past its main axis: clipped
    /// to its frame and scrolled along that axis by the position it keeps in
    /// `ScrollMemory` (`StackData.scroll_key`), with the overlay bar across
    /// that axis, as a `ScrollViewState` draws, though not one to drag.
    ///
    /// - `context`: the context.
    /// - `stack`: the stack.
    /// - `layout`: its arranged frames, unscrolled.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    fn paintScrollingStack(context: *const mod.Context, stack: mod.StackData, layout: renderer.LayoutResult, display_list: *renderer.DisplayList) std.mem.Allocator.Error!void {
        const rect = layout.frame;
        const horizontal = stack.direction.mainAxis() == .horizontal;
        const extent = Self.stackExtent(stack.direction, layout);
        const state = views.ScrollMemory.shared().state(stack.scroll_key, mod.BuildScope.shared().frame_number);
        // The cross axis fits, so a delta along it goes on to what is behind.
        state.content_width = if (horizontal) extent else rect.width;
        state.viewport_width = rect.width;
        state.content_height = if (horizontal) rect.height else extent;
        state.viewport_height = rect.height;
        state.offset = std.math.clamp(state.offset, 0, state.maxOffset());
        state.offset_x = std.math.clamp(state.offset_x, 0, state.maxOffsetX());
        state.viewport_x = rect.x;
        state.viewport_y = rect.y;
        try display_list.pushClip(rect, 0);
        defer display_list.popClip() catch |err| log.debug("clip not popped [{t}]", .{err});
        var inner = context.*;
        inner.visible = if (context.visible) |visible| (visible.intersection(rect) orelse renderer.Rect{}) else rect;
        // Registered before the children, so a scroll view inside takes the wheel first.
        if (context.scroll_regions) |regions| try regions.append(context.arena, .{ .rect = rect, .state = state, .horizontal = horizontal });
        const marks = context.markInput();
        for (stack.children, 0..) |child, index| {
            try Self.paint(&inner, child, try layout.children[index].offsetBy(context.arena, -state.offset_x, -state.offset), display_list);
        }
        context.clipInput(marks, rect);
        // The bar shows where the row stands but takes no clicks: a strip along
        // a control-high row would cover half its controls.
        if (horizontal) try views.Scrollbar.paintHorizontal(context, state, rect, display_list) else try views.Scrollbar.paint(context, state, rect, display_list);
    }

    /// How far a stack's children reach along its main axis from its leading
    /// edge (down a `Grid`, across a `GridRow`); 0 for a `ZStack` or a
    /// `FlowStack`, which never overflow it.
    ///
    /// - `direction`: the stack's direction.
    /// - `layout`: its arranged frames.
    /// - Returns: the reach, in points.
    fn stackExtent(direction: renderer.Direction, layout: renderer.LayoutResult) f32 {
        const axis = direction.mainAxis() orelse return 0;
        var reach: f32 = 0;
        for (layout.children) |child| switch (axis) {
            .horizontal => reach = @max(reach, child.frame.maxX() - layout.frame.x),
            .vertical => reach = @max(reach, child.frame.maxY() - layout.frame.y),
        };
        return reach;
    }

    /// A stack's length along its main axis.
    ///
    /// - `direction`: the stack's direction.
    /// - `rect`: its frame.
    /// - Returns: the length, in points.
    fn stackLength(direction: renderer.Direction, rect: renderer.Rect) f32 {
        return if (direction.mainAxis() == .vertical) rect.height else rect.width;
    }

    /// Paints a fixed-offset scroll view: its content, clipped.
    ///
    /// - `context`: the context.
    /// - `scroll`: the scroll view.
    /// - `rect`: its viewport.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    fn paintScroll(context: *const mod.Context, scroll: mod.ScrollData, rect: renderer.Rect, display_list: *renderer.DisplayList) std.mem.Allocator.Error!void {
        try display_list.pushClip(rect, 0);
        defer display_list.popClip() catch |err| log.debug("clip not popped [{t}]", .{err});
        const content_proposal: renderer.Proposal = if (scroll.axis == .vertical)
            .{ .width = rect.width, .height = null }
        else
            .{ .width = null, .height = rect.height };
        const content_size = try mod.ViewRenderer.measure(context, scroll.content.*, content_proposal);
        const content_rect = if (scroll.axis == .vertical)
            renderer.Rect{ .x = rect.x, .y = rect.y - scroll.offset, .width = rect.width, .height = content_size.height }
        else
            renderer.Rect{ .x = rect.x - scroll.offset, .y = rect.y, .width = content_size.width, .height = rect.height };
        // renderInto (not render): overlays are drained once, by the top-level render.
        const marks = context.markInput();
        try mod.ViewRenderer.renderInto(context, scroll.content.*, content_rect, display_list);
        context.clipInput(marks, rect);
    }

    /// Scrolls a view this frame drew partly or wholly out of the viewport
    /// into sight, by as little as it takes, and asks for the frame that
    /// shows it there.
    ///
    /// - `state`: the scroll view's state.
    /// - `frame`: the view's frame as drawn.
    /// - `viewport`: the scroll view's frame.
    fn bringIntoSight(state: *views.ScrollState, frame: renderer.Rect, viewport: renderer.Rect) void {
        const above = viewport.y - frame.y;
        const below = (frame.y + frame.height) - (viewport.y + viewport.height);
        // A view taller than the viewport shows its top.
        const step = if (above > 0) -above else if (below > 0) @min(below, -above) else return;
        const moved = std.math.clamp(state.offset + step, 0, state.maxOffset());
        if (moved == state.offset) return;
        state.offset = moved;
        // Painting on the UI thread: the frame it asks for is the next pass.
        const clock = mod.FrameClock.shared();
        clock.requestFrameAt(clock.time() + 1);
    }

    /// Paints a `ScrollViewState`: a vertical viewport scrolled by the app-owned
    /// `state.offset`. Writes back the measured content/viewport heights, clamps
    /// the offset, draws the clipped content, and (when the sink is set) registers
    /// a `ScrollRegion` for wheel routing. A `ScrollViewStateBoth` measures the
    /// content at its own width and does the same across, with `offset_x`.
    ///
    /// - `context`: the context.
    /// - `scroll`: the scroll view.
    /// - `rect`: its viewport.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    fn paintScrollState(context: *const mod.Context, scroll: mod.ScrollStateData, rect: renderer.Rect, display_list: *renderer.DisplayList) std.mem.Allocator.Error!void {
        try display_list.pushClip(rect, 0);
        defer display_list.popClip() catch |err| log.debug("clip not popped [{t}]", .{err});
        // Lower once: measuring and arranging the same nodes lets the frame's
        // measure memo serve both.
        const node = try mod.ViewLowering.buildNode(context, scroll.content.*);
        const content_size = renderer.LayoutEngine.shared().measure(node, .{ .width = if (scroll.horizontal) null else rect.width, .height = null });
        // Record geometry so maxOffset()/atBottom() are accurate, then clamp.
        const state = scroll.state;
        state.content_height = content_size.height;
        state.viewport_height = rect.height;
        // A row chosen this frame, revealed again now the viewport is known.
        state.applyPendingReveal();
        state.offset = std.math.clamp(state.offset, 0, state.maxOffset());
        var content_rect = renderer.Rect{ .x = rect.x, .y = rect.y - state.offset, .width = rect.width, .height = content_size.height };
        if (scroll.horizontal) {
            // At least the viewport's width, so rows that fill their width still do.
            state.content_width = @max(content_size.width, rect.width);
            state.viewport_width = rect.width;
            state.offset_x = std.math.clamp(state.offset_x, 0, state.maxOffsetX());
            content_rect.x = rect.x - state.offset_x;
            content_rect.width = state.content_width;
        }
        // Paint (not render): overlays are drained once, by the top-level render.
        var inner = context.*;
        inner.visible = if (context.visible) |visible| (visible.intersection(rect) orelse renderer.Rect{}) else rect;
        var target: ?renderer.Rect = null;
        inner.scroll_target = &target;
        const marks = context.markInput();
        try Self.paint(&inner, scroll.content.*, try renderer.LayoutEngine.shared().arrange(context.arena, node, content_rect), display_list);
        context.clipInput(marks, rect);
        if (target) |frame| Self.bringIntoSight(state, frame, rect);
        if (context.scroll_regions) |regions| {
            try regions.append(context.arena, .{ .rect = rect, .state = state, .horizontal = scroll.horizontal, .vertical_target = scroll.vertical_target });
        }
        state.viewport_y = rect.y;
        state.viewport_x = rect.x;
        // The scrollbar's strip takes clicks over the content's edge: press to grab
        // (or jump to) the thumb, then drag it. A hidden bar has no strip, so
        // nothing unseen takes the content's taps there.
        try views.Scrollbar.addStrip(context, state, rect);
        // The horizontal bar's strip along the bottom, registered after the
        // vertical one so it takes the corner the two share.
        if (scroll.horizontal) try views.Scrollbar.addStripHorizontal(context, state, rect);
        try views.Scrollbar.paint(context, state, rect, display_list);
        if (scroll.horizontal) try views.Scrollbar.paintHorizontal(context, state, rect, display_list);
    }

    /// Builds a `GeometryReader`'s content for `rect`'s size, then lays it out and
    /// paints it there. Building needs an arena after the frame's build has ended,
    /// so the frame arena stands in for the build arena while the content builds,
    /// and the content may measure views under this context (`BuildScope.measure`).
    ///
    /// - `context`: the context.
    /// - `geometry`: the reader.
    /// - `rect`: its frame.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    fn paintGeometry(context: *const mod.Context, geometry: mod.GeometryData, rect: renderer.Rect, display_list: *renderer.DisplayList) std.mem.Allocator.Error!void {
        const scope = mod.BuildScope.shared();
        const saved = scope.swapAllocator(context.arena);
        defer _ = scope.swapAllocator(saved);
        // The content may measure views at the size it is given (`BuildScope.measure`).
        const saved_context = scope.swapMeasureContext(context);
        defer _ = scope.swapMeasureContext(saved_context);
        const content = geometry.build(geometry.context, rect.size());
        const node = try mod.ViewLowering.buildNode(context, content);
        try Self.paint(context, content, try renderer.LayoutEngine.shared().arrange(context.arena, node, rect), display_list);
    }

    /// Paints a `VideoPlayer`. Where the runtime collects video regions it
    /// erases the frame, so the platform player's picture behind the window's
    /// surface shows through and views painted later draw over it, and
    /// registers the frame; where the platform hands its frames over
    /// (`Player.currentFrame`) it draws the latest, aspect-fit on black;
    /// elsewhere it fills it black with a video glyph.
    /// While the player plays or waits it asks for frames, so labels drawn
    /// from `Player.observe` keep up with it.
    ///
    /// - `context`: the context.
    /// - `view`: the view (its corner radius).
    /// - `video`: the player shown.
    /// - `rect`: its frame.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    fn paintVideoPlayer(context: *const mod.Context, view: mod.View, video: mod.VideoPlayerData, rect: renderer.Rect, display_list: *renderer.DisplayList) std.mem.Allocator.Error!void {
        const radius = view.modifiers.corner_radius;
        if (context.video_regions) |regions| {
            try display_list.eraseRect(rect, radius);
            const visible = if (context.visible) |shown| (shown.intersection(rect) orelse renderer.Rect{}) else rect;
            try regions.append(context.arena, .{ .player = video.player, .rect = rect, .visible = visible, .corner_radius = radius });
        } else if (video.player.currentFrame()) |picture| {
            // The platform hands its frames over: drawn here, in the surface,
            // so what is stacked over the player still draws on top.
            try display_list.fillRoundedRect(rect, radius, renderer.Color.black.multiplyAlpha(context.opacity));
            try display_list.pushClip(rect, radius);
            try display_list.drawVideoFrame(rect.aspectFit(picture.image.width, picture.image.height), picture.image, @intFromPtr(video.player), picture.generation);
            try display_list.popClip();
        } else {
            try display_list.fillRoundedRect(rect, radius, renderer.Color.black.multiplyAlpha(context.opacity));
            const side = @min(32, @min(rect.width, rect.height));
            const glyph = renderer.Rect{ .x = rect.midX() - side / 2, .y = rect.midY() - side / 2, .width = side, .height = side };
            try mod.ControlPainter.paintIcon(context, .{ .icon = .video, .size = side, .color = renderer.Color.white.withAlpha(0.35) }, glyph, display_list);
        }
        // The frame's sample: the app's own `observe` this frame took it.
        // While it plays (or seeks) its position moves on its own: a frame now
        // and then. Loading, failing, starting and stopping signal the loop
        // (`RunLoop`, `.player`) from the platform's player instead.
        const observation = video.player.observe();
        if (observation.time_control != .paused or observation.seeking) {
            const clock = mod.FrameClock.shared();
            clock.requestFrameAt(clock.time() + views.Player.refresh_interval_ms);
        }
        try context.emitAccessibility(view, rect, .image, "Video", "");
    }

    /// Paints a `NativeView`. Where the runtime collects native regions it
    /// registers the frame and paints nothing, since the platform view sits
    /// over the window's surface there; elsewhere, or with no handle, it draws
    /// a placeholder frame with a window glyph.
    ///
    /// - `context`: the context.
    /// - `view`: the view (its corner radius).
    /// - `native`: the platform view shown.
    /// - `rect`: its frame.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    fn paintNativeView(context: *const mod.Context, view: mod.View, native: mod.NativeViewData, rect: renderer.Rect, display_list: *renderer.DisplayList) std.mem.Allocator.Error!void {
        const radius = view.modifiers.corner_radius;
        if (context.native_regions) |regions| if (native.handle) |handle| {
            const visible = if (context.visible) |shown| (shown.intersection(rect) orelse renderer.Rect{}) else rect;
            try regions.append(context.arena, .{ .handle = handle, .rect = rect, .visible = visible, .corner_radius = radius });
            return;
        };
        const colors = context.theme.colors;
        try display_list.fillRoundedRect(rect, radius, colors.control_background.multiplyAlpha(context.opacity));
        try display_list.strokeRoundedRect(rect, radius, 1, colors.control_border.multiplyAlpha(context.opacity));
        const side = @min(32, @min(rect.width, rect.height));
        const glyph = renderer.Rect{ .x = rect.midX() - side / 2, .y = rect.midY() - side / 2, .width = side, .height = side };
        try mod.ControlPainter.paintIcon(context, .{ .icon = native.placeholder, .size = side, .color = colors.tertiary_label }, glyph, display_list);
    }

    /// Paints a `SceneView`: its scene's background, then the command the GPU
    /// draws the scene for (its placeholder, the frame and a cube, where it
    /// cannot), after noting in the scene where it drew it, for the camera
    /// gestures; while the scene animates, it asks for the next frame. It
    /// ignores `.opacity()`.
    ///
    /// - `context`: the context.
    /// - `view`: the view (its accessibility identifier).
    /// - `scene_view`: the scene and options.
    /// - `rect`: its frame.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    fn paintSceneView(context: *const mod.Context, view: mod.View, scene_view: mod.SceneViewData, rect: renderer.Rect, display_list: *renderer.DisplayList) std.mem.Allocator.Error!void {
        const visible = if (context.visible) |shown| (shown.intersection(rect) orelse renderer.Rect{}) else rect;
        const stamp = mod.BuildScope.shared().stamp();
        scene_view.scene.viewport = .{
            .rect = .{ rect.x, rect.y, rect.width, rect.height },
            .visible = .{ visible.x, visible.y, visible.width, visible.height },
            .frame_number = stamp.number,
            .popover_window = stamp.popover_window,
            .window = stamp.window,
            .camera_control = scene_view.options.allows_camera_control,
        };
        // `.opacity()` is not applied: the 3D content could only fade as a whole
        // through an offscreen layer, so the background and placeholder do not
        // fade either (a node fades with `SceneNode.opacity`).
        const colors = context.theme.colors;
        if (scene_view.scene.background) |background| try display_list.fillRect(rect, background);
        // The cube's ink laid over the ground first, so its edges, meeting, blend once.
        const ground = colors.control_background;
        try display_list.drawScene(rect, scene_view.scene, ground, colors.tertiary_label.over(ground));
        if (scene_view.options.animating) {
            const clock = mod.FrameClock.shared();
            clock.requestFrameAt(clock.time() + clock.frameInterval());
        }
        try context.emitAccessibility(view, rect, .image, scene_view.options.label, "");
    }

    /// The context a drag preview paints in: `context` with its viewport's
    /// cut lifted, so the preview shows whole, and no sink but the display
    /// list and the queue of drag previews, so it is for show only: its
    /// taps, hover, focus, scroll, overlays, accessibility and platform
    /// regions go nowhere, never doubling its view's.
    ///
    /// - `context`: the context the dragged view's content paints in.
    /// - Returns: the preview's context; propagates allocation failure.
    fn previewContext(context: *const mod.Context) std.mem.Allocator.Error!mod.Context {
        var shown = context.*;
        shown.visible = null;
        const discarded = try context.arena.create(std.ArrayList(views.HitRegion));
        discarded.* = .empty;
        shown.hit_regions = discarded;
        shown.hover_regions = null;
        shown.focus_regions = null;
        shown.scroll_regions = null;
        shown.scroll_target = null;
        shown.overlays = null;
        shown.a11y = null;
        shown.video_regions = null;
        shown.native_regions = null;
        shown.passthrough = null;
        shown.modal_passthrough = null;
        return shown;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "a dashed border walks the rounded outline in dashes and gaps" {
    const points = ViewPainter.outline(.{ .x = 0, .y = 0, .width = 40, .height = 20 }, 6, 2);
    try std.testing.expectEqual(points[0].x, points[points.len - 1].x);
    try std.testing.expectEqual(points[0].y, points[points.len - 1].y);
    for (points) |point| try std.testing.expect(point.x >= 1 - 0.001 and point.x <= 39 + 0.001 and point.y >= 1 - 0.001 and point.y <= 19 + 0.001);
    var list = renderer.DisplayList.init(std.testing.allocator);
    defer list.deinit();
    try ViewPainter.strokeDashed(&list, .{ .x = 0, .y = 0, .width = 40, .height = 20 }, 6, 1, renderer.Color.rgb(0, 0, 0), .{ 4, 3 }, null);
    // About 110 points of outline in 7-point periods: some fifteen dashes, each one or more segments.
    try std.testing.expect(list.commands.items.len >= 12);
}

test "a dashed border draws only the dashes in sight, and nothing for a rect that is not finite" {
    var list = renderer.DisplayList.init(std.testing.allocator);
    defer list.deinit();
    const black = renderer.Color.rgb(0, 0, 0);
    // A view a million points tall, a screenful of it in sight: a screenful of dashes, not a million points' worth.
    const tall: renderer.Rect = .{ .x = 0, .y = 0, .width = 200, .height = 1_000_000 };
    const shown: renderer.Rect = .{ .x = 0, .y = 500_000, .width = 200, .height = 700 };
    try ViewPainter.strokeDashed(&list, tall, 6, 1, black, .{ 4, 3 }, shown);
    try std.testing.expect(list.commands.items.len > 100 and list.commands.items.len < 1000);
    for (list.commands.items) |command| switch (command) {
        .line => |line| try std.testing.expect(@max(line.start.y, line.end.y) >= shown.y - 2 and @min(line.start.y, line.end.y) <= shown.maxY() + 2),
        else => {},
    };
    // Out of sight altogether: nothing.
    list.clearCommands();
    try ViewPainter.strokeDashed(&list, .{ .x = 0, .y = 0, .width = 40, .height = 20 }, 6, 1, black, .{ 4, 3 }, .{ .x = 100, .y = 100, .width = 10, .height = 10 });
    try std.testing.expectEqual(@as(usize, 0), list.commands.items.len);
    // Not finite, or no dash: nothing, and it returns.
    try ViewPainter.strokeDashed(&list, .{ .x = 0, .y = 0, .width = std.math.inf(f32), .height = 20 }, 6, 1, black, .{ 4, 3 }, null);
    try ViewPainter.strokeDashed(&list, .{ .x = std.math.nan(f32), .y = 0, .width = 40, .height = 20 }, 6, 1, black, .{ 4, 3 }, null);
    try ViewPainter.strokeDashed(&list, .{ .x = 0, .y = 0, .width = 40, .height = 20 }, 6, 1, black, .{ 0, 0 }, null);
    try std.testing.expectEqual(@as(usize, 0), list.commands.items.len);
    // In sight whole, it draws as it does with nothing culled.
    try ViewPainter.strokeDashed(&list, .{ .x = 0, .y = 0, .width = 40, .height = 20 }, 6, 1, black, .{ 4, 3 }, null);
    const unculled = list.commands.items.len;
    list.clearCommands();
    try ViewPainter.strokeDashed(&list, .{ .x = 0, .y = 0, .width = 40, .height = 20 }, 6, 1, black, .{ 4, 3 }, .{ .x = -10, .y = -10, .width = 100, .height = 100 });
    try std.testing.expectEqual(unculled, list.commands.items.len);
}

test "a dash phase stepped over at once lands where walking it would" {
    const lengths = [2]f32{ 4, 3 };
    var walked: DashPhase = .{ .left = 4 };
    var jumped: DashPhase = .{ .left = 4 };
    var distance: f32 = 0;
    while (distance < 25) : (distance += 0.5) walked.consume(0.5, lengths);
    jumped.advance(25, lengths);
    try std.testing.expectEqual(walked.drawing, jumped.drawing);
    try std.testing.expectApproxEqAbs(walked.left, jumped.left, 0.001);
}
