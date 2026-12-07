//! Layout: stacks, spacers, dividers, the empty view, grids (`Grid`, the
//! lazy grids), scroll views, the overlay scrollbars a scroll view draws, the
//! geometry reader and split views.

const std = @import("std");
const log = std.log.scoped(.ziggui_layout_module);
const mod = @import("../module.zig");

/// Children stacked vertically.
pub const VStack = @import("stacks.zig").VStack;
/// Children side by side.
pub const HStack = @import("stacks.zig").HStack;
/// Children layered front to back.
pub const ZStack = @import("stacks.zig").ZStack;
/// Children side by side, wrapping into rows as wide as offered.
pub const FlowStack = @import("stacks.zig").FlowStack;
/// A slice mapped to views, spliced into the enclosing stack.
pub const ForEach = @import("stacks.zig").ForEach;
/// Flexible space in a stack.
pub const Spacer = @import("spacer.zig").Spacer;
/// Flexible space with a least length.
pub const MinSpacer = @import("spacer.zig").MinSpacer;
/// A hairline across a stack.
pub const Divider = @import("divider.zig").Divider;
/// A vertical hairline.
pub const VDivider = @import("divider.zig").VDivider;
/// A view that draws nothing.
pub const Empty = @import("empty.zig").Empty;
/// A vertical scroll view at the top.
pub const ScrollView = @import("scroll_view.zig").ScrollView;
/// A scroll view at a fixed offset.
pub const ScrollViewOffset = @import("scroll_view.zig").ScrollViewOffset;
/// A scrolling viewport whose offset lives in a `ScrollState`.
pub const ScrollViewState = @import("scroll_view.zig").ScrollViewState;
/// A viewport that scrolls both ways, its offsets in a `ScrollState`.
pub const ScrollViewStateBoth = @import("scroll_view.zig").ScrollViewStateBoth;
/// Content built from the size it is laid out at.
pub const GeometryReader = @import("geometry_reader.zig").GeometryReader;
/// Rows whose cells share columns, as SwiftUI's `Grid`.
pub const Grid = @import("grid.zig").Grid;
/// A `Grid`'s row of cells, as SwiftUI's `GridRow`.
pub const GridRow = @import("grid.zig").GridRow;
/// A grid that fills rows of a fixed column count.
pub const LazyVGrid = @import("grid.zig").LazyVGrid;
/// A grid that fills columns of a fixed row count.
pub const LazyHGrid = @import("grid.zig").LazyHGrid;
/// Two panes side by side, like SwiftUI's `HSplitView`.
pub const HSplitView = @import("split_view.zig").HSplitView;
/// Two panes stacked, like SwiftUI's `VSplitView`.
pub const VSplitView = @import("split_view.zig").VSplitView;
/// Where a split view's divider sits.
pub const SplitState = @import("split_state.zig").SplitState;
/// The overlay scrollbars a scroll view draws and drags.
pub const Scrollbar = @import("scrollbar.zig").Scrollbar;
/// A scrollbar thumb along one axis.
pub const Thumb = @import("scrollbar.zig").Thumb;

// -----------------------------------------------------------------------------
// From the views module

/// The build arena (from the views module).
pub const BuildScope = mod.BuildScope;
/// A type-erased tap handler (from the views module).
pub const Callback = mod.Callback;
/// Routes pointer events to a frame's regions (from the views module).
pub const PointerInput = mod.PointerInput;
/// A filled rectangle (from the views module).
pub const Rectangle = mod.Rectangle;
/// Where stateless scroll views keep their positions (from the views module).
pub const ScrollMemory = mod.ScrollMemory;
/// A scroll view's app-owned offsets (from the views module).
pub const ScrollState = mod.ScrollState;
/// Builds stack views (from the views module).
pub const StackBuilder = mod.StackBuilder;
/// Builds grid views (from the views module).
pub const GridBuilder = mod.GridBuilder;
/// Builds grid rows (from the views module).
pub const GridRowBuilder = mod.GridRowBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = mod.TestWindow;
/// A node of the view tree (from the views module).
pub const View = mod.View;
/// What a frame is painted with (from the views module).
pub const Context = mod.Context;
/// The frame clock the recorder and the clip player ask frames of (from the views module).
pub const FrameClock = mod.FrameClock;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("stacks.zig");
    _ = @import("spacer.zig");
    _ = @import("divider.zig");
    _ = @import("empty.zig");
    _ = @import("grid.zig");
    _ = @import("scroll_view.zig");
    _ = @import("geometry_reader.zig");
    _ = @import("split_view.zig");
    _ = @import("split_state.zig");
    _ = @import("scrollbar.zig");
}
