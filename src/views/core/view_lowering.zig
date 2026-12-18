//! Lowers a view tree to the renderer's layout tree.

const std = @import("std");
const log = std.log.scoped(.ziggui_view_lowering);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// The width or height a filling leaf may grow to.
const infinity = std.math.inf(f32);

/// The width a measured paragraph wraps to when the proposal leaves it open.
const unbounded_width: f32 = 1_000_000;

/// Measurement state captured for a `WrappedText` when it is lowered to a
/// measured node. Allocated in the frame arena, so the engine can call
/// `measure` during both the measure and arrange passes. The wrap uses the
/// live proposed width.
const WrappedTextMeasure = struct {
    const Self = @This();

    /// The face the text is measured in.
    face: *const renderer.TtfFont,

    /// The frame arena.
    arena: std.mem.Allocator,

    /// The text.
    string: []const u8,

    /// Its size.
    pixel_size: f32,

    /// The most lines it shows (`.lineLimit()`), or null for all.
    line_limit: ?u16 = null,

    /// The text's size wrapped to the proposed width.
    ///
    /// - `pointer`: the `WrappedTextMeasure`.
    /// - `proposal`: the proposed size.
    /// - Returns: the wrapped size.
    fn measure(pointer: *const anyopaque, proposal: renderer.Proposal) renderer.Size {
        const self: *const Self = @ptrCast(@alignCast(pointer));
        const line_height = renderer.TextShaper.init(self.face).lineHeight(self.pixel_size);
        const max_width = proposal.width orelse unbounded_width;
        const lines = mod.BuildScope.shared().wrapText(self.arena, self.face, self.string, self.pixel_size, max_width);
        var width: f32 = 0;
        for (lines) |line| width = @max(width, line.width);
        const shown = if (self.line_limit) |limit| @min(lines.len, limit) else lines.len;
        return .{
            .width = @min(width, max_width),
            .height = @as(f32, @floatFromInt(shown)) * line_height,
        };
    }
};

/// A scaled-to-fit image's size for a proposal: as large as the proposal
/// allows with its aspect kept, so an image offered a width is as tall as
/// that width makes it (SwiftUI's `.resizable().aspectRatio(contentMode: .fit)`),
/// and its pixels' size when nothing is proposed.
const ImageFitMeasure = struct {
    const Self = @This();

    /// The image's width, in pixels.
    width: f32,

    /// The image's height, in pixels.
    height: f32,

    /// The image's size fitted to the proposal.
    ///
    /// - `pointer`: the `ImageFitMeasure`.
    /// - `proposal`: the proposed size; an infinite or missing length leaves that side open.
    /// - Returns: the fitted size; zero for an empty image.
    fn measure(pointer: *const anyopaque, proposal: renderer.Proposal) renderer.Size {
        const self: *const Self = @ptrCast(@alignCast(pointer));
        if (self.width <= 0 or self.height <= 0) return .{};
        const across = Self.bounded(proposal.width);
        const down = Self.bounded(proposal.height);
        const scale = if (across != null and down != null)
            @min(across.? / self.width, down.? / self.height)
        else if (across) |width|
            width / self.width
        else if (down) |height|
            height / self.height
        else
            1;
        return .{ .width = self.width * scale, .height = self.height * scale };
    }

    /// A proposed length a fit can scale to: finite and not negative.
    ///
    /// - `length`: the proposed length, or null.
    /// - Returns: the length, or null when it leaves the side open.
    fn bounded(length: ?f32) ?f32 {
        const value = length orelse return null;
        return if (std.math.isFinite(value) and value >= 0) value else null;
    }
};

/// Measurement state captured for a scroll view that fits its content
/// (`ScrollStateData.fits_content`) when it is lowered to a measured node.
/// The content is lowered only when a measure needs its height: offered a
/// height (a window's, a sheet's), the scroll view takes it, and only the
/// painter lowers the content.
const ScrollFitMeasure = struct {
    const Self = @This();

    /// The context the scroll view was lowered in, copied to the frame arena.
    context: mod.Context,
    /// The scroll view's content.
    view: mod.View,
    /// The content's layout node once a measure lowered it (frame arena).
    content: *?renderer.Node,

    /// The scroll view's size: the height offered, or, offered none, the
    /// content's height at the width offered.
    ///
    /// - `pointer`: the `ScrollFitMeasure`.
    /// - `proposal`: the proposed size.
    /// - Returns: the size.
    fn measure(pointer: *const anyopaque, proposal: renderer.Proposal) renderer.Size {
        const self: *const Self = @ptrCast(@alignCast(pointer));
        if (proposal.width != null and proposal.height != null) return .{ .width = proposal.width.?, .height = proposal.height.? };
        const node = self.contentNode() catch |err| {
            log.warn("scroll content not measured: {s}", .{@errorName(err)});
            return .{ .width = proposal.width orelse 0, .height = proposal.height orelse 0 };
        };
        const content = renderer.LayoutEngine.shared().measure(node, .{ .width = proposal.width, .height = null });
        return .{ .width = proposal.width orelse content.width, .height = proposal.height orelse content.height };
    }

    /// The content's layout node, lowered on first use and kept.
    ///
    /// - `self`: the measure.
    /// - Returns: the node; propagates allocation failure.
    fn contentNode(self: *const Self) std.mem.Allocator.Error!renderer.Node {
        if (self.content.*) |node| return node;
        const node = try ViewLowering.buildNode(&self.context, self.view);
        self.content.* = node;
        return node;
    }
};

/// Measurement state captured for a `RichText` when it is lowered to a
/// measured node.
const RichTextMeasure = struct {
    const Self = @This();

    /// The frame arena.
    arena: std.mem.Allocator,

    /// The paragraph.
    spans: []const views.Span,

    /// The faces its spans are drawn in.
    faces: views.RichFaces,

    /// Its base size.
    pixel_size: f32,

    /// Line height as a multiple of the size.
    line_multiple: f32,

    /// Preformatted (no wrapping).
    preformatted: bool,

    /// The paragraph's size laid out at the proposed width.
    ///
    /// - `pointer`: the `RichTextMeasure`.
    /// - `proposal`: the proposed size.
    /// - Returns: the laid-out size.
    fn measure(pointer: *const anyopaque, proposal: renderer.Proposal) renderer.Size {
        const self: *const Self = @ptrCast(@alignCast(pointer));
        const max_width = proposal.width orelse unbounded_width;
        const laid_out = mod.BuildScope.shared().layoutRich(self.arena, self.spans, self.faces, self.pixel_size, self.line_multiple, max_width, self.preformatted) catch return .{};
        return .{ .width = @min(laid_out.width, max_width), .height = laid_out.height };
    }
};

/// Turns views into layout nodes: each view's content becomes a leaf, stack
/// or measured node, wrapped in padding and frame nodes for its modifiers.
pub const ViewLowering = struct {
    const Self = @This();

    /// The layout node for `view` and its modifiers.
    ///
    /// - `parent_context`: the context the view inherits.
    /// - `view`: the view.
    /// - Returns: the node, in the frame arena; propagates allocation failure.
    pub fn buildNode(parent_context: *const mod.Context, view: mod.View) std.mem.Allocator.Error!renderer.Node {
        var styled = parent_context.*;
        styled.applyFontModifiers(view);
        styled.applyEnvironment(view);
        // A form's labels share one column, as wide as the widest of them.
        if (view.modifiers.form_columns) styled.form_label_width = Self.widestFormLabel(&styled, view);
        const context = &styled;
        var node = try Self.buildContentNode(context, view);
        // Always a node of its own, so the painter can step into it: outside a
        // form it has no width and sizes to the label.
        if (view.modifiers.form_label) {
            const child = try context.arena.create(renderer.Node);
            child.* = node;
            // Beside a row taller than itself (a pop-up, a field), the label is
            // centered in that row, level with the control's text, as macOS
            // lines them up; else it keeps to the top.
            const label_height = renderer.LayoutEngine.shared().measure(child.*, .unspecified).height;
            const level = context.form_row_height > label_height;
            node = .{ .frame = .{
                .width = context.form_label_width,
                .height = if (level) context.form_row_height else null,
                .alignment = if (level) .trailing else .topTrailing,
                .child = child,
            } };
        }
        if (view.modifiers.padding) |insets| {
            const child = try context.arena.create(renderer.Node);
            child.* = node;
            node = .{ .padding = .{ .insets = insets, .child = child } };
        }
        if (view.modifiers.frame) |frame| {
            const child = try context.arena.create(renderer.Node);
            child.* = node;
            node = .{ .frame = .{
                .width = frame.width,
                .height = frame.height,
                .min_width = frame.min_width,
                .max_width = frame.max_width,
                .min_height = frame.min_height,
                .max_height = frame.max_height,
                .alignment = frame.alignment,
                .child = child,
            } };
        }
        if (view.modifiers.fixed_width) {
            const child = try context.arena.create(renderer.Node);
            child.* = node;
            node = .{ .frame = .{ .width = renderer.LayoutEngine.shared().measure(child.*, .unspecified).width, .child = child } };
        }
        return node;
    }

    /// The layout node for `view`'s content alone.
    ///
    /// - `context`: the context, the view's font modifiers applied.
    /// - `view`: the view.
    /// - Returns: the node; propagates allocation failure.
    pub fn buildContentNode(context: *const mod.Context, view: mod.View) std.mem.Allocator.Error!renderer.Node {
        switch (view.kind) {
            .empty => return .{ .leaf = renderer.SizingHints.fixedSize(.{}) },
            .spacer => |spacer| return .{ .spacer = .{ .min_length = spacer.min_length } },
            .divider => {
                const hair = context.theme.metrics.hairline;
                return .{ .leaf = .{
                    .min = .{ .width = 0, .height = hair },
                    .ideal = .{ .width = 10, .height = hair },
                    .max = .{ .width = infinity, .height = hair },
                } };
            },
            .verticalDivider => {
                const hair = context.theme.metrics.hairline;
                return .{ .leaf = .{
                    .min = .{ .width = hair, .height = 0 },
                    .ideal = .{ .width = hair, .height = 10 },
                    .max = .{ .width = hair, .height = infinity },
                } };
            },
            .text => |text| {
                const pixel_size = context.resolvedFontSize(view);
                const text_width = renderer.TextShaper.init(context.cache.face).measureLineWidth(text.string, pixel_size);
                const line_height = renderer.TextShaper.init(context.cache.face).lineHeight(pixel_size);
                // A line of text may shrink below its natural width (down to an
                // ellipsis) so the layout can fit it to a narrow column; it is
                // painted tail-truncated (SwiftUI's `.lineLimit(1)`). Were it
                // rigid, one wider than its column would push the stack holding
                // it past its parent's edges.
                const ellipsis_width = renderer.TextShaper.init(context.cache.face).measureLineWidth("…", pixel_size);
                return .{ .leaf = .{
                    .min = .{ .width = @min(ellipsis_width, text_width), .height = line_height },
                    .ideal = .{ .width = text_width, .height = line_height },
                    .max = .{ .width = text_width, .height = line_height },
                } };
            },
            .wrappedText => |wrapped| {
                const pixel_size = context.resolvedFontSize(view);
                const measure = try context.arena.create(WrappedTextMeasure);
                measure.* = .{ .face = context.cache.face, .arena = context.arena, .string = wrapped.string, .pixel_size = pixel_size, .line_limit = view.modifiers.line_limit };
                return .{ .measured = .{ .context = measure, .measure_fn = WrappedTextMeasure.measure } };
            },
            .richText => |rich| {
                const measure = try context.arena.create(RichTextMeasure);
                measure.* = .{ .arena = context.arena, .spans = rich.spans, .faces = context.richFaces(), .pixel_size = context.resolvedFontSize(view), .line_multiple = rich.line_multiple, .preformatted = rich.preformatted };
                return .{ .measured = .{ .context = measure, .measure_fn = RichTextMeasure.measure } };
            },
            .shape, .canvas => return .{ .leaf = .{
                .min = .{},
                .ideal = .{ .width = 10, .height = 10 },
                .max = .{ .width = infinity, .height = infinity },
            } },
            .button => |button| {
                // A link's title is in the font around it, a push button's in the body's.
                const label_size = if (mod.ControlPainter.isLink(context, button)) context.font_size else context.theme.typography.body.size;
                return .{ .leaf = Self.shrinkingLabel(context, Self.buttonSize(context, button), button.label, label_size) };
            },
            .toggle => |toggle| {
                const checkbox = context.resolvedToggleStyle() == .checkbox;
                const measures = mod.ControlMetrics.checkbox(context.checkbox_style, &context.theme.typography);
                const pixel_size = if (checkbox) measures.label_size else context.theme.typography.body.size;
                const label_width: f32 = if (toggle.label.len > 0) renderer.TextShaper.init(context.cache.face).measureLineWidth(toggle.label, pixel_size) else 0;
                const line_height = renderer.TextShaper.init(context.cache.face).lineHeight(pixel_size);
                if (checkbox) {
                    // As wide as the box and its label: a click beside it is not on it.
                    const width = measures.side + (if (toggle.label.len > 0) measures.gap + label_width else 0);
                    return .{ .leaf = Self.shrinkingLabel(context, .{ .width = width, .height = @max(line_height, measures.side) }, toggle.label, pixel_size) };
                }
                const gap: f32 = if (toggle.label.len > 0) 8 else 0;
                const height = @max(line_height, mod.ControlMetrics.switch_height);
                const shrunk = Self.shrinkingLabel(context, .{ .width = label_width + gap + mod.ControlMetrics.switch_width, .height = height }, toggle.label, pixel_size);
                return .{ .leaf = .{
                    .min = shrunk.min,
                    .ideal = .{ .width = label_width + gap + mod.ControlMetrics.switch_width, .height = height },
                    .max = .{ .width = infinity, .height = height },
                } };
            },
            .slider => return .{ .leaf = .{
                .min = .{ .width = 60, .height = mod.ControlMetrics.slider_height },
                .ideal = .{ .width = 140, .height = mod.ControlMetrics.slider_height },
                .max = .{ .width = infinity, .height = mod.ControlMetrics.slider_height },
            } },
            .stepper => |stepper| {
                const pixel_size = context.theme.typography.body.size;
                const label_width: f32 = if (stepper.label.len > 0) renderer.TextShaper.init(context.cache.face).measureLineWidth(stepper.label, pixel_size) else 0;
                const line_height = renderer.TextShaper.init(context.cache.face).lineHeight(pixel_size);
                const gap: f32 = if (stepper.label.len > 0) 8 else 0;
                const height = @max(line_height, context.theme.metrics.control_height);
                return .{ .leaf = .{
                    .min = .{ .width = label_width + gap + mod.ControlMetrics.stepper_width, .height = height },
                    .ideal = .{ .width = label_width + gap + mod.ControlMetrics.stepper_width, .height = height },
                    .max = .{ .width = infinity, .height = height },
                } };
            },
            .progress => return .{ .leaf = .{
                .min = .{ .width = 60, .height = mod.ControlMetrics.progress_height },
                .ideal = .{ .width = 140, .height = mod.ControlMetrics.progress_height },
                .max = .{ .width = infinity, .height = mod.ControlMetrics.progress_height },
            } },
            .image => |image| {
                const image_width: f32 = @floatFromInt(image.image.width);
                const image_height: f32 = @floatFromInt(image.image.height);
                // A scaled-to-fit image takes as much of what it is offered as
                // its aspect allows, shrinking to 0 or growing past its pixels
                // (it's drawn aspect-fit), so a width offered sets its height.
                // A plain image is rigid at its native pixel size.
                if (view.modifiers.scaled_to_fit) {
                    const measure = try context.arena.create(ImageFitMeasure);
                    measure.* = .{ .width = image_width, .height = image_height };
                    return .{ .measured = .{ .context = measure, .measure_fn = ImageFitMeasure.measure } };
                }
                return .{ .leaf = renderer.SizingHints.fixedSize(.{ .width = image_width, .height = image_height }) };
            },
            .icon => |icon| return .{ .leaf = renderer.SizingHints.fixedSize(.{ .width = icon.size, .height = icon.size }) },
            .iconButton => |icon_button| {
                if (icon_button.round_side > 0) return .{ .leaf = renderer.SizingHints.fixedSize(.{ .width = icon_button.round_side, .height = icon_button.round_side }) };
                // As tall as the theme's controls, so it stands level with a
                // titled button beside it, and never narrower than tall.
                const height = @max(icon_button.size + 2 * mod.ControlMetrics.icon_button_padding_y, context.theme.metrics.control_height);
                return .{ .leaf = renderer.SizingHints.fixedSize(.{
                    .width = @max(icon_button.size + 2 * mod.ControlMetrics.icon_button_padding_x, height),
                    .height = height,
                }) };
            },
            .label => |label| {
                const pixel_size = context.resolvedFontSize(view);
                const text_width = renderer.TextShaper.init(context.cache.face).measureLineWidth(label.title, pixel_size);
                const line_height = renderer.TextShaper.init(context.cache.face).lineHeight(pixel_size);
                return .{ .leaf = renderer.SizingHints.fixedSize(.{
                    .width = mod.ControlMetrics.label_icon_size + mod.ControlMetrics.label_gap + text_width,
                    .height = @max(line_height, mod.ControlMetrics.label_icon_size),
                }) };
            },
            // A picture fills what it is offered; its ideal is a 16:9 frame,
            // not the video's size, so the layout never jumps as an item loads.
            .videoPlayer => return .{ .leaf = .{
                .min = .{},
                .ideal = .{ .width = 480, .height = 270 },
                .max = .{ .width = infinity, .height = infinity },
            } },
            // A platform view, or a 3D scene, fills what it is offered, like a picture.
            .nativeView, .sceneView => return .{ .leaf = .{
                .min = .{},
                .ideal = .{ .width = 480, .height = 320 },
                .max = .{ .width = infinity, .height = infinity },
            } },
            .scrollState => |scroll| {
                if (scroll.fits_content and !scroll.horizontal) {
                    const measure = try context.arena.create(ScrollFitMeasure);
                    const content = try context.arena.create(?renderer.Node);
                    content.* = null;
                    measure.* = .{ .context = context.*, .view = scroll.content.*, .content = content };
                    return .{ .measured = .{ .context = measure, .measure_fn = ScrollFitMeasure.measure } };
                }
                return .{ .leaf = .{
                    .min = .{},
                    .ideal = .{ .width = 200, .height = 200 },
                    .max = .{ .width = infinity, .height = infinity },
                } };
            },
            .scroll, .geometry => return .{ .leaf = .{
                .min = .{},
                .ideal = .{ .width = 200, .height = 200 },
                .max = .{ .width = infinity, .height = infinity },
            } },
            .textField => {
                // As tall as a control, or as its line in the font it paints in
                // (`TextViewPainter.paintTextField`) and the padding, when taller.
                const line_height = renderer.TextShaper.init(context.cache.face).lineHeight(context.resolvedFontSize(view));
                const height = @max(context.theme.metrics.control_height, line_height + 2 * mod.ControlMetrics.text_field_vertical_padding);
                return .{ .leaf = .{
                    .min = .{ .width = 80, .height = height },
                    .ideal = .{ .width = 180, .height = height },
                    .max = .{ .width = infinity, .height = height },
                } };
            },
            // The editor fills the space it is offered (the gutter/scroll live inside).
            // At least one line plus its padding, so a frame can make a
            // single-line editor (a composer) exactly as tall as it asks.
            .textEditor => return .{ .leaf = .{
                .min = .{ .width = 120, .height = renderer.TextShaper.init(context.cache.face).lineHeight(context.resolvedFontSize(view)) + 2 * (view.modifiers.content_margins orelse 8) },
                .ideal = .{ .width = 360, .height = 220 },
                .max = .{ .width = infinity, .height = infinity },
            } },
            .picker => |picker| {
                if (context.resolvedPickerStyle() == .menu) return .{ .leaf = Self.shrinkingMenuPicker(context, picker) };
                // Each segment its label's width and the padding either side, as
                // macOS sizes segments to their content (`paintPicker` divides
                // the width given in the same proportions).
                const width = mod.ControlPainter.segmentsWidth(context, picker.options);
                const height = context.theme.metrics.control_height;
                return .{ .leaf = .{
                    .min = .{ .width = width, .height = height },
                    .ideal = .{ .width = width, .height = height },
                    .max = .{ .width = infinity, .height = height },
                } };
            },
            .stack => |stack| {
                const nodes = try context.arena.alloc(renderer.Node, stack.children.len);
                // A `LabeledContent` row: its label learns the height of the
                // content's first row, to sit level with it.
                var label_context = context.*;
                if (stack.direction == .horizontal and stack.children.len >= 2 and stack.children[0].modifiers.form_label) {
                    label_context.form_row_height = try Self.firstRowHeight(context, stack.children[1]);
                }
                for (stack.children, 0..) |child, index| nodes[index] = try Self.buildNode(if (index == 0) &label_context else context, child);
                return .{ .stack = .{
                    .direction = stack.direction,
                    .spacing = stack.spacing,
                    .alignment = stack.alignment,
                    .children = nodes,
                    .column_spacing = stack.column_spacing,
                    .column_alignments = if (stack.direction == .grid) try Self.gridColumnAlignments(context.arena, stack.children) else &.{},
                } };
            },
            .group => |group| {
                // A bare group (not inside a stack) behaves like a VStack.
                const nodes = try context.arena.alloc(renderer.Node, group.len);
                for (group, 0..) |child, index| nodes[index] = try Self.buildNode(context, child);
                return .{ .stack = .{ .direction = .vertical, .spacing = 8, .alignment = .center, .children = nodes } };
            },
        }
    }

    /// A grid's columns' alignments, from its rows' cells: the first
    /// `.gridColumnAlignment` down each column, null for a column with none.
    ///
    /// - `arena`: the frame arena.
    /// - `rows`: the grid's children; only the cells of its rows that lower
    ///   to a grid row (`isGridRow`) count.
    /// - Returns: the alignments, by column; propagates allocation failure.
    pub fn gridColumnAlignments(arena: std.mem.Allocator, rows: []const mod.View) std.mem.Allocator.Error![]const ?renderer.HorizontalAlignment {
        var count: usize = 0;
        for (rows) |row| {
            if (Self.isGridRow(row)) count = @max(count, row.kind.stack.children.len);
        }
        const alignments = try arena.alloc(?renderer.HorizontalAlignment, count);
        @memset(alignments, null);
        for (rows) |row| {
            if (!Self.isGridRow(row)) continue;
            for (row.kind.stack.children, 0..) |cell, column| {
                if (alignments[column] == null) alignments[column] = cell.modifiers.grid_column_alignment;
            }
        }
        return alignments;
    }

    /// Whether a grid's child lowers to a row of cells in the grid's columns:
    /// a `GridRow` with no modifier that wraps its node (a padding, a frame,
    /// `.fixedSize()`, a form label). A wrapped one is laid out as a row of its
    /// own across the grid (`GridLayout`), its cells side by side as an
    /// `HStack`'s, so its cells' `.gridColumnAlignment` aligns no column.
    ///
    /// - `view`: the grid's child.
    /// - Returns: true for a bare `GridRow`.
    pub fn isGridRow(view: mod.View) bool {
        if (view.kind != .stack or view.kind.stack.direction != .gridRow) return false;
        return view.modifiers.padding == null and view.modifiers.frame == null and !view.modifiers.fixed_width and !view.modifiers.form_label;
    }

    /// The height of a view's first row: a vertical stack's first child's,
    /// another stack's tallest child's, else the view's own (a form row's
    /// content, whose label sits level with it).
    ///
    /// - `context`: the context.
    /// - `view`: the view.
    /// - Returns: the height, in points; propagates allocation failure.
    pub fn firstRowHeight(context: *const mod.Context, view: mod.View) std.mem.Allocator.Error!f32 {
        switch (view.kind) {
            .stack => |stack| {
                if (stack.children.len == 0) return 0;
                if (stack.direction.mainAxis() == .vertical) return Self.firstRowHeight(context, stack.children[0]);
                var tallest: f32 = 0;
                for (stack.children) |child| tallest = @max(tallest, try Self.firstRowHeight(context, child));
                return tallest;
            },
            else => return renderer.LayoutEngine.shared().measure(try Self.buildNode(context, view), .unspecified).height,
        }
    }

    /// A menu-style picker's size: wide enough for its widest option (or its
    /// prompt, when wider) and the theme family's trailing mark, as tall as a
    /// control. A borderless one (a find bar's menus, as Xcode's) is as wide as
    /// its chosen title and its mark alone, so the cell around it places them.
    ///
    /// - `context`: the context.
    /// - `picker`: the picker.
    /// - Returns: the size.
    pub fn menuPickerSize(context: *const mod.Context, picker: mod.PickerData) renderer.Size {
        const pixel_size = context.theme.typography.body.size;
        const shaper = renderer.TextShaper.init(context.cache.face);
        var widest: f32 = 0;
        for (picker.options) |option| widest = @max(widest, shaper.measureLineWidth(option, pixel_size));
        widest = @max(widest, shaper.measureLineWidth(picker.prompt, pixel_size));
        const bare = context.theme.menu_picker.chrome == .bare;
        const height = @max(shaper.lineHeight(pixel_size), if (bare) mod.ControlMetrics.popup_bare_height else context.theme.metrics.control_height);
        // The mark's box measured from the trailing edge of a zero-width frame.
        const mark = mod.ControlPainter.menuPickerMark(context.theme.menu_picker, .{ .width = 0, .height = height });
        if (context.button_style == .borderless) {
            // No disc around its mark, so a chevron's gap whatever the family.
            return .{ .width = shaper.measureLineWidth(picker.chosenTitle() orelse picker.prompt, pixel_size) + mod.ControlMetrics.popup_chevron_gap - mark.x, .height = height };
        }
        if (bare) return .{ .width = widest + mod.ControlMetrics.popup_disc_gap - mark.x, .height = height };
        return .{ .width = mod.ControlMetrics.control_horizontal_padding + widest + mod.ControlMetrics.popup_chevron_gap - mark.x, .height = height };
    }

    /// A labelled control's sizing: as wide as `ideal` when there is room, and
    /// narrowing, as a one-line `Text` does, to its chrome and the label's "…"
    /// when there is not, so a row of them fits its stack; the painter cuts the
    /// label to the width given (`Context.truncateToWidth`).
    ///
    /// - `context`: the context.
    /// - `ideal`: the control's size with its whole label.
    /// - `label`: the label.
    /// - `pixel_size`: the label's size.
    /// - Returns: the sizing.
    pub fn shrinkingLabel(context: *const mod.Context, ideal: renderer.Size, label: []const u8, pixel_size: f32) renderer.SizingHints {
        const shaper = renderer.TextShaper.init(context.cache.face);
        const label_width = shaper.measureLineWidth(label, pixel_size);
        const ellipsis_width = shaper.measureLineWidth("…", pixel_size);
        var hints = renderer.SizingHints.fixedSize(ideal);
        hints.min.width = ideal.width - label_width + @min(ellipsis_width, label_width);
        return hints;
    }

    /// A menu-style picker's sizing: `menuPickerSize` when there is room,
    /// down to its chrome and the widest title's "…" (a borderless one's
    /// chosen title's) when there is not.
    ///
    /// - `context`: the context.
    /// - `picker`: the picker.
    /// - Returns: the sizing.
    pub fn shrinkingMenuPicker(context: *const mod.Context, picker: mod.PickerData) renderer.SizingHints {
        const pixel_size = context.theme.typography.body.size;
        const shaper = renderer.TextShaper.init(context.cache.face);
        var widest: []const u8 = picker.prompt;
        if (context.button_style == .borderless) {
            widest = picker.chosenTitle() orelse picker.prompt;
        } else for (picker.options) |option| {
            if (shaper.measureLineWidth(option, pixel_size) > shaper.measureLineWidth(widest, pixel_size)) widest = option;
        }
        return Self.shrinkingLabel(context, Self.menuPickerSize(context, picker), widest, pixel_size);
    }

    /// A button's size: its label, icon and key cap between the control's
    /// padding, as tall as a control.
    ///
    /// - `context`: the context.
    /// - `button`: the button.
    /// - Returns: the size.
    pub fn buttonSize(context: *const mod.Context, button: mod.ButtonData) renderer.Size {
        // A link is its title, in the font around it, after its glyph when it
        // has one, as SwiftUI's link `Label`; no chrome and no key cap.
        if (mod.ControlPainter.isLink(context, button)) {
            const shaper = renderer.TextShaper.init(context.cache.face);
            const glyph_width: f32 = if (button.icon != null) mod.ControlMetrics.button_icon_size + mod.ControlMetrics.button_icon_gap else 0;
            const glyph_height: f32 = if (button.icon != null) mod.ControlMetrics.button_icon_size else 0;
            return .{ .width = glyph_width + shaper.measureLineWidth(button.label, context.font_size), .height = @max(shaper.lineHeight(context.font_size), glyph_height) };
        }
        const pixel_size = context.theme.typography.body.size;
        const label_width = renderer.TextShaper.init(context.cache.face).measureLineWidth(button.label, pixel_size);
        const line_height = renderer.TextShaper.init(context.cache.face).lineHeight(pixel_size);
        const icon_width: f32 = if (button.icon != null) mod.ControlMetrics.button_icon_size + mod.ControlMetrics.button_icon_gap else 0;
        const key_width: f32 = if (button.shortcut) |key| mod.ControlMetrics.button_key_gap + mod.ControlPainter.keyCapSize(context, key).width else 0;
        return .{
            .width = icon_width + label_width + key_width + 2 * mod.ControlMetrics.control_horizontal_padding,
            .height = @max(line_height, context.theme.metrics.control_height),
        };
    }

    /// The width of the widest form label in `view`'s subtree, each measured
    /// in its own font, as layout (and the painter, which lays a scroll view's
    /// content out again) reaches a `Form`; a form nested in it keeps its own
    /// column. A `GeometryReader`'s content, built only as it paints, is not seen.
    ///
    /// - `context`: the context at the form.
    /// - `view`: the form, or a view inside it.
    /// - Returns: the width, 0 with no label.
    pub fn widestFormLabel(context: *const mod.Context, view: mod.View) f32 {
        var styled = context.*;
        styled.applyFontModifiers(view);
        if (view.modifiers.form_label) {
            return switch (view.kind) {
                .text => |text| renderer.TextShaper.init(styled.cache.face).measureLineWidth(text.string, styled.resolvedFontSize(view)),
                else => 0,
            };
        }
        var widest: f32 = 0;
        switch (view.kind) {
            .stack => |stack| for (stack.children) |child| {
                if (!child.modifiers.form_columns) widest = @max(widest, Self.widestFormLabel(&styled, child));
            },
            .scroll => |scroll| if (!scroll.content.modifiers.form_columns) {
                widest = @max(widest, Self.widestFormLabel(&styled, scroll.content.*));
            },
            .scrollState => |scroll| if (!scroll.content.modifiers.form_columns) {
                widest = @max(widest, Self.widestFormLabel(&styled, scroll.content.*));
            },
            else => {},
        }
        return widest;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a line limit caps a wrapped paragraph's height at its lines" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const font = renderer.FontFile.default();
    const text = "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen";
    var measure: WrappedTextMeasure = .{ .face = &font.face, .arena = arena.allocator(), .string = text, .pixel_size = 13 };
    const line_height = renderer.TextShaper.init(&font.face).lineHeight(13);
    const all = WrappedTextMeasure.measure(&measure, .{ .width = 80 });
    try std.testing.expect(all.height > 2 * line_height);
    measure.line_limit = 2;
    const limited = WrappedTextMeasure.measure(&measure, .{ .width = 80 });
    try std.testing.expectEqual(2 * line_height, limited.height);
}

test "a scaled-to-fit image takes what it is offered with its aspect kept" {
    const measure: ImageFitMeasure = .{ .width = 200, .height = 100 };
    // Nothing offered: its pixels.
    try std.testing.expectEqual(renderer.Size{ .width = 200, .height = 100 }, ImageFitMeasure.measure(&measure, .{}));
    // A width alone sets its height, smaller or larger.
    try std.testing.expectEqual(renderer.Size{ .width = 80, .height = 40 }, ImageFitMeasure.measure(&measure, .{ .width = 80 }));
    try std.testing.expectEqual(renderer.Size{ .width = 400, .height = 200 }, ImageFitMeasure.measure(&measure, .{ .width = 400 }));
    // A height alone sets its width; both, the tighter of the two.
    const by_height = ImageFitMeasure.measure(&measure, .{ .height = 30 });
    try std.testing.expectApproxEqAbs(@as(f32, 60), by_height.width, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 30), by_height.height, 0.001);
    try std.testing.expectEqual(renderer.Size{ .width = 100, .height = 50 }, ImageFitMeasure.measure(&measure, .{ .width = 100, .height = 96 }));
    // An infinite side is no bound; an empty image takes no room.
    try std.testing.expectEqual(renderer.Size{ .width = 80, .height = 40 }, ImageFitMeasure.measure(&measure, .{ .width = 80, .height = std.math.inf(f32) }));
    const empty: ImageFitMeasure = .{ .width = 0, .height = 100 };
    try std.testing.expectEqual(renderer.Size{}, ImageFitMeasure.measure(&empty, .{ .width = 80 }));
}
