//! KDE overlay support. winit 0.30 cannot set stacking order or restore
//! absolute window positions on a native Wayland surface.

use std::env;
use winit::platform::x11::EventLoopBuilderExtX11;
use winit::raw_window_handle::{HasWindowHandle, RawWindowHandle};

fn prefer_xwayland(desktop: &str, display: &str, wayland_socket: bool) -> bool {
    desktop
        .split(':')
        .any(|name| name.eq_ignore_ascii_case("KDE"))
        && display.starts_with(':')
        && !wayland_socket
}

/// Called once at the start of main, before eframe or worker threads start.
pub fn event_loop_hook() -> Option<eframe::EventLoopBuilderHook> {
    // Let winit handle X11-only sessions, explicit Wayland sockets and
    // other desktops. Unsetting DISPLAY opts into native Wayland on KDE.
    if env::var_os("WAYLAND_DISPLAY").is_none_or(|v| v.is_empty())
        || !prefer_xwayland(
            &env::var("XDG_CURRENT_DESKTOP").unwrap_or_default(),
            &env::var("DISPLAY").unwrap_or_default(),
            env::var_os("WAYLAND_SOCKET").is_some(),
        )
    {
        return None;
    }

    if x11rb::xcb_ffi::XCBConnection::connect(None).is_err() {
        // Even under native Wayland, egui's clipboard tries to open DISPLAY.
        // Clear a stale value in this single-threaded process before startup.
        env::remove_var("DISPLAY");
        return None;
    }
    Some(Box::new(|builder| {
        builder.with_x11();
    }))
}

pub fn is_wayland(cc: &eframe::CreationContext<'_>) -> bool {
    matches!(
        cc.window_handle().map(|handle| handle.as_raw()),
        Ok(RawWindowHandle::Wayland(_))
    )
}

#[test]
fn kde_overlay_uses_x11_only_when_available() {
    assert!(prefer_xwayland("KDE", ":0", false));
    assert!(prefer_xwayland("plasma:KDE", ":1", false));
    assert!(!prefer_xwayland("KDE", "", false));
    assert!(!prefer_xwayland("KDE", "other-host:0", false));
    assert!(!prefer_xwayland("KDE", ":0", true));
    assert!(!prefer_xwayland("GNOME", ":0", false));
}
