//! System information: how the window draws (noted by the SDL runtime), the
//! media player behind `Player`, and the audio outputs, read into a
//! `SystemReport` and shown by `SystemInfoView`, an app's "System Info" sheet;
//! and the platform services an app reaches through backends: authentication,
//! file panels, the clipboard, the time zone, the keychain, notifications, and
//! the screensaver and sleep it holds off (`PowerAssertions`).

const std = @import("std");
const log = std.log.scoped(.ziggui_system_module);
const mod = @import("../module.zig");

/// How the window's frames are drawn: GPU, software, or not yet known.
pub const GraphicsRenderer = @import("system_report.zig").GraphicsRenderer;
/// One reading of the system (`SystemInfo.report`).
pub const SystemReport = @import("system_report.zig").SystemReport;
/// The system facts the runtime notes, and the report over them.
pub const SystemInfo = @import("system_info.zig").SystemInfo;
/// A `SystemReport` as a columned form.
pub const SystemInfoView = @import("system_info_view.zig").SystemInfoView;
/// How the window draws and the media player, as a columned form.
pub const VideoInfoView = @import("system_info_view.zig").VideoInfoView;
/// The audio output in use and the devices, as a columned form.
pub const AudioInfoView = @import("system_info_view.zig").AudioInfoView;
/// What the owner must prove: biometrics, or biometrics else the login password (`LAPolicy`).
pub const AuthenticationPolicy = @import("authentication_backend.zig").AuthenticationPolicy;
/// The biometry a device has: none, Touch ID, Face ID, Optic ID (`LABiometryType`).
pub const BiometryType = @import("authentication_backend.zig").BiometryType;
/// Whether a policy can be evaluated now, or why not.
pub const AuthenticationAvailability = @import("authentication_backend.zig").AuthenticationAvailability;
/// Why an evaluation did not succeed (`LAError`).
pub const AuthenticationFailure = @import("authentication_backend.zig").AuthenticationFailure;
/// How an evaluation ended: succeeded, or failed and why.
pub const AuthenticationResult = @import("authentication_backend.zig").AuthenticationResult;
/// The platform's device-owner authentication, installed by the runtime.
pub const AuthenticationBackend = @import("authentication_backend.zig").AuthenticationBackend;
/// Where an `AuthenticationContext`'s evaluation stands.
pub const AuthenticationStatus = @import("authentication_context.zig").AuthenticationStatus;
/// Device-owner authentication (Touch ID) modeled on `LAContext`, app-owned and polled.
pub const AuthenticationContext = @import("authentication_context.zig").AuthenticationContext;
/// A fake authentication backend for tests.
pub const TestAuthentication = @import("test_authentication.zig").TestAuthentication;
/// A file dialog's filter: a label and its extensions (`.{ .name = "Images", .pattern = "png;gif" }`).
pub const FileFilter = @import("file_dialog_backend.zig").FileFilter;
/// Which panel a `FileDialogRequest` asks for: open a file, choose a folder, save a file.
pub const FileDialogKind = @import("file_dialog_backend.zig").FileDialogKind;
/// One panel as `FileDialog` hands it to the backend.
pub const FileDialogRequest = @import("file_dialog_backend.zig").FileDialogRequest;
/// The platform's open and save panels, installed by the runtime.
pub const FileDialogBackend = @import("file_dialog_backend.zig").FileDialogBackend;
/// What an open panel offers (filters, macOS content types) and the folder it opens in.
pub const FileDialogOptions = @import("file_dialog.zig").FileDialogOptions;
/// What a save panel offers, the folder it opens in and the name it starts with.
pub const FileSaveOptions = @import("file_dialog.zig").FileSaveOptions;
/// What a finished `FileDialog` returned.
pub const FileDialogResult = @import("file_dialog.zig").FileDialogResult;
/// The system's open and save panels, one at a time, polled with `takeResult`.
pub const FileDialog = @import("file_dialog.zig").FileDialog;
/// A fake file dialog backend for tests.
pub const TestFileDialog = @import("test_file_dialog.zig").TestFileDialog;
/// The platform's clipboard and URL handler, installed by the runtime.
pub const ClipboardBackend = @import("clipboard_backend.zig").ClipboardBackend;
/// The system clipboard and the OS URL handler.
pub const Clipboard = @import("clipboard.zig").Clipboard;
/// A fake clipboard backend for tests.
pub const TestClipboard = @import("test_clipboard.zig").TestClipboard;
/// The platform's time zone and clock style, installed by the runtime.
pub const TimeZoneBackend = @import("time_zone_backend.zig").TimeZoneBackend;
/// The device's time zone (UTC headless): offsets, local parts, the clock style.
pub const TimeZone = @import("time_zone.zig").TimeZone;
/// A moment broken into its calendar's and clock's parts.
pub const DateComponents = @import("date_components.zig").DateComponents;
/// The platform's keychain (generic-password items by service and account), installed by the runtime.
pub const KeychainBackend = @import("keychain_backend.zig").KeychainBackend;
/// One service's secrets in the system keychain (none kept headless).
pub const Keychain = @import("keychain.zig").Keychain;
/// A fake keychain backend for tests, held in memory.
pub const TestKeychain = @import("test_keychain.zig").TestKeychain;
/// Whether the app may show notifications.
pub const UserNotificationAuthorization = @import("user_notification_backend.zig").UserNotificationAuthorization;
/// One button on a notification.
pub const UserNotificationAction = @import("user_notification_backend.zig").UserNotificationAction;
/// A notification to show.
pub const UserNotification = @import("user_notification_backend.zig").UserNotification;
/// The platform's notification banners, installed by the runtime.
pub const UserNotificationBackend = @import("user_notification_backend.zig").UserNotificationBackend;
/// A click on a notification or one of its buttons.
pub const UserNotificationResponse = @import("user_notifications.zig").UserNotificationResponse;
/// The system's notification banners, and the clicks on them, polled with `takeResponse`.
pub const UserNotifications = @import("user_notifications.zig").UserNotifications;
/// A fake notifications backend for tests.
pub const TestUserNotifications = @import("test_user_notifications.zig").TestUserNotifications;
/// Whether an app lets the screensaver and sleep come while it is open (both, by default).
pub const PowerSettings = @import("power_settings.zig").PowerSettings;
/// The platform's power assertions, installed by the runtime.
pub const PowerAssertionBackend = @import("power_assertion_backend.zig").PowerAssertionBackend;
/// The screensaver and sleep the app keeps away (nothing held headless).
pub const PowerAssertions = @import("power_assertions.zig").PowerAssertions;
/// A Settings sheet's Allow screensaver and Allow sleep toggles over a `PowerSettings`.
pub const PowerControls = @import("power_controls.zig").PowerControls;

// -----------------------------------------------------------------------------
// From the views module

/// A node of the view tree (from the views module).
pub const View = mod.View;
/// The frame's arena and tokens (from the views module).
pub const BuildScope = mod.BuildScope;
/// Stacks built from slices (from the views module).
pub const StackBuilder = mod.StackBuilder;
/// A line of text (from the views module).
pub const Text = mod.Text;
/// A two-way value a control reads and sets (from the views module).
pub const Binding = mod.Binding;
/// A function and its context, called on a tap or change (from the views module).
pub const Callback = mod.Callback;
/// An on/off switch or checkbox with a label (from the views module).
pub const Toggle = mod.Toggle;
/// A vertical stack (from the views module).
pub const VStack = mod.VStack;
/// A push button (from the views module).
pub const Button = mod.Button;
/// One page of a `Settings` sheet: its label, icon and content (from the views module).
pub const Tab = mod.Tab;
/// Text made safe to draw (from the views module).
pub const DisplayText = mod.DisplayText;
/// A columned form (from the views module).
pub const Form = mod.Form;
/// A form's section (from the views module).
pub const Section = mod.Section;
/// A form's labeled row (from the views module).
pub const LabeledContent = mod.LabeledContent;
/// One audio output (from the views module).
pub const AudioOutput = mod.AudioOutput;
/// The audio outputs (from the views module).
pub const AudioOutputs = mod.AudioOutputs;
/// The media player (its installed backend's name and version) (from the views module).
pub const Player = mod.Player;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = mod.TestWindow;
/// A text field's buffer, caret and selection (`Clipboard.copySelection`, `.paste`) (from the views module).
pub const TextFieldState = mod.TextFieldState;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("system_report.zig");
    _ = @import("system_info.zig");
    _ = @import("system_info_view.zig");
    _ = @import("authentication_backend.zig");
    _ = @import("authentication_context.zig");
    _ = @import("test_authentication.zig");
    _ = @import("file_dialog_backend.zig");
    _ = @import("file_dialog.zig");
    _ = @import("test_file_dialog.zig");
    _ = @import("clipboard_backend.zig");
    _ = @import("clipboard.zig");
    _ = @import("time_zone_backend.zig");
    _ = @import("time_zone.zig");
    _ = @import("date_components.zig");
    _ = @import("test_clipboard.zig");
    _ = @import("keychain_backend.zig");
    _ = @import("keychain.zig");
    _ = @import("test_keychain.zig");
    _ = @import("user_notification_backend.zig");
    _ = @import("user_notifications.zig");
    _ = @import("test_user_notifications.zig");
    _ = @import("power_settings.zig");
    _ = @import("power_assertion_backend.zig");
    _ = @import("power_assertions.zig");
    _ = @import("power_controls.zig");
}
