//! Native Win32 helpers for transparent click-through overlay, atomic positioning,
//! taskbar-aware monitor work areas, and 120Hz+ smooth window dragging.

#[derive(Debug, Clone, Copy, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MonitorWorkArea {
    /// Taskbar-excluded work area in logical pixels.
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
    /// Full monitor bounds in logical pixels.
    pub full_x: f64,
    pub full_y: f64,
    pub full_width: f64,
    pub full_height: f64,
    pub scale_factor: f64,
}

#[cfg(windows)]
mod imp {
    use super::MonitorWorkArea;
    use std::ffi::c_void;
    use std::mem::size_of;

    #[repr(C)]
    #[derive(Clone, Copy, Default)]
    struct POINT {
        x: i32,
        y: i32,
    }

    #[repr(C)]
    #[derive(Clone, Copy, Default)]
    struct RECT {
        left: i32,
        top: i32,
        right: i32,
        bottom: i32,
    }

    #[repr(C)]
    struct MONITORINFO {
        cb_size: u32,
        rc_monitor: RECT,
        rc_work: RECT,
        dw_flags: u32,
    }

    const GWL_EXSTYLE: i32 = -20;
    const WS_EX_TRANSPARENT: u32 = 0x0000_0020;

    const SWP_NOSIZE: u32 = 0x0001;
    const SWP_NOZORDER: u32 = 0x0004;
    const SWP_NOACTIVATE: u32 = 0x0010;
    const SWP_NOOWNERZORDER: u32 = 0x0200;

    const CREATE_NEW_CONSOLE: u32 = 0x0000_0010;
    const CREATE_UNICODE_ENVIRONMENT: u32 = 0x0000_0400;

    #[repr(C)]
    struct STARTUPINFOW {
        cb: u32,
        lp_reserved: *mut u16,
        lp_desktop: *mut u16,
        lp_title: *mut u16,
        dw_x: u32,
        dw_y: u32,
        dw_x_size: u32,
        dw_y_size: u32,
        dw_x_count_chars: u32,
        dw_y_count_chars: u32,
        dw_fill_attribute: u32,
        dw_flags: u32,
        w_show_window: u16,
        cb_reserved2: u16,
        lp_reserved2: *mut u8,
        h_std_input: isize,
        h_std_output: isize,
        h_std_error: isize,
    }

    #[repr(C)]
    #[derive(Default)]
    struct PROCESS_INFORMATION {
        h_process: isize,
        h_thread: isize,
        dw_process_id: u32,
        dw_thread_id: u32,
    }

    const MONITOR_DEFAULTTONEAREST: u32 = 2;
    const MDT_EFFECTIVE_DPI: u32 = 0;

    const SM_SWAPBUTTON: i32 = 23;
    const VK_LBUTTON: i32 = 0x01;
    const VK_RBUTTON: i32 = 0x02;

    // Windows 11 DWM attributes to suppress 1px accent border & corner rounding on transparent overlays.
    // NOTE: Never disable DWMWA_NCRENDERING_POLICY — doing so falls back to classic GDI titlebar painting on click!
    const DWMWA_WINDOW_CORNER_PREFERENCE: u32 = 33;
    const DWMWCP_DONOTROUND: u32 = 1;
    const DWMWA_BORDER_COLOR: u32 = 34;
    const DWMWA_COLOR_NONE: u32 = 0xFFFF_FFFE;

    #[link(name = "user32")]
    extern "system" {
        fn GetCursorPos(lp_point: *mut POINT) -> i32;
        fn GetWindowRect(hwnd: isize, lp_rect: *mut RECT) -> i32;
        fn GetWindowLongW(hwnd: isize, n_index: i32) -> i32;
        fn SetWindowPos(
            hwnd: isize,
            hwnd_insert_after: isize,
            x: i32,
            y: i32,
            cx: i32,
            cy: i32,
            u_flags: u32,
        ) -> i32;
        fn GetAsyncKeyState(v_key: i32) -> i16;
        fn GetSystemMetrics(n_index: i32) -> i32;
        fn MonitorFromPoint(pt: POINT, dw_flags: u32) -> isize;
        fn MonitorFromWindow(hwnd: isize, dw_flags: u32) -> isize;
        fn GetMonitorInfoW(hmonitor: isize, lpmi: *mut MONITORINFO) -> i32;
    }

    #[link(name = "dwmapi")]
    extern "system" {
        fn DwmSetWindowAttribute(
            hwnd: isize,
            dw_attribute: u32,
            pv_attribute: *const c_void,
            cb_attribute: u32,
        ) -> i32;
    }

    #[link(name = "shcore")]
    extern "system" {
        fn GetDpiForMonitor(
            hmonitor: isize,
            dpi_type: u32,
            dpi_x: *mut u32,
            dpi_y: *mut u32,
        ) -> i32;
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn CreateProcessW(
            lp_application_name: *const u16,
            lp_command_line: *mut u16,
            lp_process_attributes: *const c_void,
            lp_thread_attributes: *const c_void,
            b_inherit_handles: i32,
            dw_creation_flags: u32,
            lp_environment: *const c_void,
            lp_current_directory: *const u16,
            lp_startup_info: *const STARTUPINFOW,
            lp_process_information: *mut PROCESS_INFORMATION,
        ) -> i32;
        fn CloseHandle(h_object: isize) -> i32;
        fn GetLastError() -> u32;
    }

    /// Suppress Windows 11 DWM border and corner rounding on transparent overlays.
    /// Safely ignored on Windows 10 where attributes 33/34 are unsupported.
    pub fn configure_transparent_overlay(hwnd: isize) {
        unsafe {
            let corner_pref: u32 = DWMWCP_DONOTROUND;
            let _ = DwmSetWindowAttribute(
                hwnd,
                DWMWA_WINDOW_CORNER_PREFERENCE,
                (&corner_pref as *const u32).cast::<c_void>(),
                size_of::<u32>() as u32,
            );

            let no_border: u32 = DWMWA_COLOR_NONE;
            let _ = DwmSetWindowAttribute(
                hwnd,
                DWMWA_BORDER_COLOR,
                (&no_border as *const u32).cast::<c_void>(),
                size_of::<u32>() as u32,
            );
        }
    }

    pub fn get_cursor_pos() -> Option<(i32, i32)> {
        let mut pt = POINT::default();
        let ok = unsafe { GetCursorPos(&mut pt) };
        if ok != 0 {
            Some((pt.x, pt.y))
        } else {
            None
        }
    }

    pub fn get_window_rect(hwnd: isize) -> Option<(i32, i32, i32, i32)> {
        let mut r = RECT::default();
        let ok = unsafe { GetWindowRect(hwnd, &mut r) };
        if ok != 0 {
            Some((r.left, r.top, r.right, r.bottom))
        } else {
            None
        }
    }

    pub fn set_window_bounds_atomic(hwnd: isize, x: i32, y: i32, w: i32, h: i32) {
        unsafe {
            SetWindowPos(
                hwnd,
                0,
                x,
                y,
                w.max(16),
                h.max(16),
                SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER,
            );
        }
    }

    pub fn set_window_pos_atomic(hwnd: isize, x: i32, y: i32) {
        unsafe {
            SetWindowPos(
                hwnd,
                0,
                x,
                y,
                0,
                0,
                SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER,
            );
        }
    }

    pub fn is_window_click_through(hwnd: isize) -> bool {
        let ex = unsafe { GetWindowLongW(hwnd, GWL_EXSTYLE) } as u32;
        (ex & WS_EX_TRANSPARENT) != 0
    }

    pub fn is_primary_mouse_button_down() -> bool {
        unsafe {
            let swapped = GetSystemMetrics(SM_SWAPBUTTON) != 0;
            let vk = if swapped { VK_RBUTTON } else { VK_LBUTTON };
            (GetAsyncKeyState(vk) as u16 & 0x8000) != 0
        }
    }

    fn monitor_info_from_handle(hmon: isize) -> Option<MonitorWorkArea> {
        if hmon == 0 {
            return None;
        }
        let mut mi = MONITORINFO {
            cb_size: size_of::<MONITORINFO>() as u32,
            rc_monitor: RECT::default(),
            rc_work: RECT::default(),
            dw_flags: 0,
        };
        let ok = unsafe { GetMonitorInfoW(hmon, &mut mi) };
        if ok == 0 {
            return None;
        }
        let mut dpi_x: u32 = 96;
        let mut dpi_y: u32 = 96;
        let hr = unsafe { GetDpiForMonitor(hmon, MDT_EFFECTIVE_DPI, &mut dpi_x, &mut dpi_y) };
        let scale = if hr == 0 && dpi_x >= 72 {
            (dpi_x as f64) / 96.0
        } else {
            1.0
        };
        Some(MonitorWorkArea {
            x: mi.rc_work.left as f64 / scale,
            y: mi.rc_work.top as f64 / scale,
            width: (mi.rc_work.right - mi.rc_work.left) as f64 / scale,
            height: (mi.rc_work.bottom - mi.rc_work.top) as f64 / scale,
            full_x: mi.rc_monitor.left as f64 / scale,
            full_y: mi.rc_monitor.top as f64 / scale,
            full_width: (mi.rc_monitor.right - mi.rc_monitor.left) as f64 / scale,
            full_height: (mi.rc_monitor.bottom - mi.rc_monitor.top) as f64 / scale,
            scale_factor: scale,
        })
    }

    pub fn monitor_work_area_for_point(phys_x: i32, phys_y: i32) -> Option<MonitorWorkArea> {
        let hmon = unsafe { MonitorFromPoint(POINT { x: phys_x, y: phys_y }, MONITOR_DEFAULTTONEAREST) };
        monitor_info_from_handle(hmon)
    }

    pub fn monitor_work_area_for_window(hwnd: isize) -> Option<MonitorWorkArea> {
        let hmon = unsafe { MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST) };
        monitor_info_from_handle(hmon)
    }

    /// Launches a fresh, fully interactive PowerShell console window without inheriting any
    /// redirected stdio handles or SSH/CI environment variables that break OAuth browser sign-in
    /// or PSReadLine.
    pub fn spawn_interactive_powershell(
        literal_cmd: &str,
        extra_env: Option<(&str, &str)>,
    ) -> Result<(), String> {
        use std::collections::BTreeMap;
        use std::ffi::OsStr;
        use std::os::windows::ffi::OsStrExt;

        const SCRUB_KEYS: &[&str] = &[
            "SSH_CLIENT",
            "SSH_CONNECTION",
            "SSH_TTY",
            "TERM",
            "CI",
            "AGY_ACP_FORCE_FILE_STORAGE",
            "AGY_CLI_FORCE_FILE_TOKEN_STORAGE",
        ];

        // Case-insensitive sorted environment block required by CreateProcessW + CREATE_UNICODE_ENVIRONMENT
        let mut env_map: BTreeMap<String, (String, String)> = BTreeMap::new();
        for (k, v) in std::env::vars() {
            let upper = k.to_ascii_uppercase();
            if SCRUB_KEYS.contains(&upper.as_str()) {
                continue;
            }
            env_map.insert(upper, (k, v));
        }
        if let Some((ek, ev)) = extra_env {
            env_map.insert(ek.to_ascii_uppercase(), (ek.to_string(), ev.to_string()));
        }

        let mut env_block: Vec<u16> = Vec::new();
        for (_upper, (k, v)) in env_map {
            let entry = format!("{}={}", k, v);
            env_block.extend(OsStr::new(&entry).encode_wide());
            env_block.push(0);
        }
        env_block.push(0);

        let cmdline = format!("powershell.exe -NoExit -Command \"{}\"", literal_cmd);
        let mut cmdline_w: Vec<u16> = OsStr::new(&cmdline).encode_wide().collect();
        cmdline_w.push(0);

        let mut si: STARTUPINFOW = unsafe { std::mem::zeroed() };
        si.cb = size_of::<STARTUPINFOW>() as u32;
        let mut pi = PROCESS_INFORMATION::default();

        let ok = unsafe {
            CreateProcessW(
                std::ptr::null(),
                cmdline_w.as_mut_ptr(),
                std::ptr::null(),
                std::ptr::null(),
                0, // bInheritHandles = FALSE: never inherit redirected GUI/pipe stdio handles!
                CREATE_NEW_CONSOLE | CREATE_UNICODE_ENVIRONMENT,
                env_block.as_ptr().cast::<c_void>(),
                std::ptr::null(),
                &si,
                &mut pi,
            )
        };

        if ok == 0 {
            let err = unsafe { GetLastError() };
            return Err(format!("启动终端失败 (Win32 error {})", err));
        }

        unsafe {
            if pi.h_thread != 0 {
                CloseHandle(pi.h_thread);
            }
            if pi.h_process != 0 {
                CloseHandle(pi.h_process);
            }
        }
        Ok(())
    }
}

#[cfg(not(windows))]
mod imp {
    use super::MonitorWorkArea;

    pub fn configure_transparent_overlay(_hwnd: isize) {}
    pub fn get_cursor_pos() -> Option<(i32, i32)> { None }
    pub fn get_window_rect(_hwnd: isize) -> Option<(i32, i32, i32, i32)> { None }
    pub fn set_window_bounds_atomic(_hwnd: isize, _x: i32, _y: i32, _w: i32, _h: i32) {}
    pub fn set_window_pos_atomic(_hwnd: isize, _x: i32, _y: i32) {}
    pub fn is_window_click_through(_hwnd: isize) -> bool { false }
    pub fn is_primary_mouse_button_down() -> bool { false }
    pub fn monitor_work_area_for_point(_phys_x: i32, _phys_y: i32) -> Option<MonitorWorkArea> { None }
    pub fn monitor_work_area_for_window(_hwnd: isize) -> Option<MonitorWorkArea> { None }
    pub fn spawn_interactive_powershell(
        _literal_cmd: &str,
        _extra_env: Option<(&str, &str)>,
    ) -> Result<(), String> {
        Err("仅支持 Windows 平台".into())
    }
}

pub use imp::*;
