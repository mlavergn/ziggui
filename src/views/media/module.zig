//! Media playback: a `Player` modeled on AVFoundation's `AVPlayer`, the
//! `PlayerBackend` the SDL runtime plugs a platform player into, and the
//! `VideoPlayer` view that shows a player's picture, with
//! `VideoPlayerControls` for the standard controls over it; and live capture:
//! a `CaptureSession` on a `CaptureSource` (a camera, or an iPhone's screen),
//! shown by a `CapturePreview`, through the `CaptureBackend` the runtime
//! installs. Web pages are in `web/`, and `NativeView` in `window/`.

const std = @import("std");
const log = std.log.scoped(.ziggui_media_module);

/// Whether a player's item can play.
pub const PlayerStatus = @import("player_observation.zig").PlayerStatus;
/// What a player is doing with time: paused, waiting, playing.
pub const PlayerTimeControl = @import("player_observation.zig").PlayerTimeControl;
/// One sample of a player's state (`Player.observe`).
pub const PlayerObservation = @import("player_observation.zig").PlayerObservation;
/// What a player is doing, as `Player.statePublisher` sends each change.
pub const PlayerState = @import("player_state.zig").PlayerState;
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
/// How a `Player` plays a live stream (`Player.setLiveOptions`).
pub const PlayerLiveOptions = @import("player_live_options.zig").PlayerLiveOptions;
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
/// What a capture session is doing.
pub const CaptureState = @import("capture_backend.zig").CaptureState;
/// One sample of a capture session (`CaptureSession.observe`).
pub const CaptureObservation = @import("capture_backend.zig").CaptureObservation;
/// A platform's capture operations, installed by the SDL runtime.
pub const CaptureBackend = @import("capture_backend.zig").CaptureBackend;
/// What a capture source captures: a camera or a device's screen.
pub const CaptureSourceKind = @import("capture_source.zig").CaptureSourceKind;
/// What `CaptureSource.list` includes.
pub const CaptureSourceOptions = @import("capture_source.zig").CaptureSourceOptions;
/// One camera or screen to capture (`list`, `named`).
pub const CaptureSource = @import("capture_source.zig").CaptureSource;
/// How `CaptureSession.start` starts.
pub const CaptureStartOptions = @import("capture_session.zig").CaptureStartOptions;
/// A live capture of one source, modeled on `AVCaptureSession` (`start`, `observe`, `setMuted`).
pub const CaptureSession = @import("capture_session.zig").CaptureSession;
/// A capture session's live picture in the view tree.
pub const CapturePreview = @import("capture_preview.zig").CapturePreview;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
