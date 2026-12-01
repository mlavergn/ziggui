//! Media playback: a `Player` modeled on AVFoundation's `AVPlayer`, the
//! `PlayerBackend` the SDL runtime plugs a platform player into, and the
//! `VideoPlayer` view that shows a player's picture, with
//! `VideoPlayerControls` for the standard controls over it. Web pages are in
//! `web/`, and `NativeView` in `window/`.

const std = @import("std");
const log = std.log.scoped(.ziggui_media_module);

/// Whether a player's item can play.
pub const PlayerStatus = @import("player_observation.zig").PlayerStatus;
/// What a player is doing with time: paused, waiting, playing.
pub const PlayerTimeControl = @import("player_observation.zig").PlayerTimeControl;
/// One sample of a player's state (`Player.observe`).
pub const PlayerObservation = @import("player_observation.zig").PlayerObservation;
/// Audio or subtitles, for `Player.tracks` and `selectTrack`.
pub const PlayerTrackKind = @import("player_track.zig").PlayerTrackKind;
/// One audio or subtitle track of a player's item.
pub const PlayerTrack = @import("player_track.zig").PlayerTrack;
/// A platform media player's operations, installed by the SDL runtime.
pub const PlayerBackend = @import("player_backend.zig").PlayerBackend;
/// One picture a platform player hands to ziggui to draw, and its generation.
pub const PlayerFrame = @import("player_backend.zig").PlayerFrame;
/// A media player modeled on `AVPlayer` (`replaceCurrentItem`, `play`, `seek`, `observe`, `tracks`).
pub const Player = @import("player.zig").Player;
/// A player's picture in the view tree.
pub const VideoPlayer = @import("video_player.zig").VideoPlayer;
/// The standard controls over a `VideoPlayer`: full screen, volume, transport, scrubber.
pub const VideoPlayerControls = @import("video_player_controls.zig").VideoPlayerControls;
/// What a `VideoPlayerControls` keeps across frames; app-owned.
pub const VideoPlayerControlsState = @import("video_player_controls_state.zig").VideoPlayerControlsState;
/// The standard controls with the app's own among them.
pub const VideoPlayerControlsWith = @import("video_player_controls.zig").VideoPlayerControlsWith;
/// The app's views the standard controls place among their own.
pub const VideoPlayerControlsAccessories = @import("video_player_controls_accessories.zig").VideoPlayerControlsAccessories;
/// A button drawn as the standard controls' are.
pub const VideoPlayerControlButton = @import("video_player_controls.zig").VideoPlayerControlButton;
/// A menu among the controls: a control button showing its items in a popover.
pub const VideoPlayerControlMenu = @import("video_player_controls.zig").VideoPlayerControlMenu;
/// An audio player's controls in one bar, as a podcast player draws them.
pub const AudioPlayerControls = @import("audio_player_controls.zig").AudioPlayerControls;
/// What an `AudioPlayerControls` keeps across frames; app-owned.
pub const AudioPlayerControlsState = @import("audio_player_controls_state.zig").AudioPlayerControlsState;
/// The look the media controls share: symbols, labels and pills, times.
pub const MediaControlStyle = @import("media_control_style.zig").MediaControlStyle;

// -----------------------------------------------------------------------------
// From the views module

/// A read/write handle on a `State` (from the views module).
pub const Binding = @import("../module.zig").Binding;
/// The build arena (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// A type-erased tap handler (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// Text made safe to draw: each invalid UTF-8 byte becomes U+FFFD (from the views module).
pub const DisplayText = @import("../module.zig").DisplayText;
/// Nothing, taking no room (from the views module).
pub const Empty = @import("../module.zig").Empty;
/// The app's millisecond clock and scrollbar fade timing (`FrameClock.shared()`) (from the views module).
pub const FrameClock = @import("../module.zig").FrameClock;
/// Children side by side (from the views module).
pub const HStack = @import("../module.zig").HStack;
/// An icon from the icon font (from the views module).
pub const Icon = @import("../module.zig").Icon;
/// A value picked along a track (from the views module).
pub const Slider = @import("../module.zig").Slider;
/// Flexible space in a stack (from the views module).
pub const Spacer = @import("../module.zig").Spacer;
/// Builds stack views (from the views module).
pub const StackBuilder = @import("../module.zig").StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = @import("../module.zig").TestWindow;
/// One line of text (from the views module).
pub const Text = @import("../module.zig").Text;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// Children stacked vertically (from the views module).
pub const VStack = @import("../module.zig").VStack;
/// Children layered front to back (from the views module).
pub const ZStack = @import("../module.zig").ZStack;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("audio_player_controls.zig");
    _ = @import("audio_player_controls_state.zig");
    _ = @import("media_control_style.zig");
    _ = @import("player.zig");
    _ = @import("player_backend.zig");
    _ = @import("player_observation.zig");
    _ = @import("player_track.zig");
    _ = @import("video_player.zig");
    _ = @import("video_player_controls.zig");
    _ = @import("video_player_controls_accessories.zig");
    _ = @import("video_player_controls_state.zig");
}
