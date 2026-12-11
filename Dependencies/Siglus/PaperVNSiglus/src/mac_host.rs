//! macOS 上的宿主：照 siglus_rs 的 ios_host.rs，把画面画在 PaperVN 给的 NSView（CAMetalLayer）上，
//! 由 SwiftUI 的显示链接每帧调用。siglus_rs 自己的 macOS 宿主（pump_host）会另开窗口，不能放进 App 的界面。
//!
//! 接口名和 iOS 版相同（siglus_ios_*），PaperVN 的 Swift 代码两个平台共用；另外加了鼠标接口。

#![cfg(target_os = "macos")]

use std::ffi::{CStr, c_char, c_void};
use std::ptr::NonNull;

use raw_window_handle::{AppKitDisplayHandle, AppKitWindowHandle, RawDisplayHandle, RawWindowHandle};
use siglus_scene_vm::host::{
    SiglusHost, SiglusHostConfig, SiglusNativeMessageBoxCallback, cstr_opt, cstr_required,
    default_frame_interval_ms,
};
use siglus_scene_vm::render::Renderer;
use siglus_scene_vm::runtime::input::VmMouseButton;

unsafe fn host<'a>(handle: *mut c_void) -> Option<&'a mut SiglusHost> {
    unsafe { (handle as *mut SiglusHost).as_mut() }
}

unsafe fn build_host(
    ns_view: *mut c_void,
    surface_width: u32,
    surface_height: u32,
    native_scale_factor: f64,
    game_root_utf8: *const c_char,
) -> anyhow::Result<Box<SiglusHost>> {
    let view = NonNull::new(ns_view).ok_or_else(|| anyhow::anyhow!("ns_view is null"))?;
    let game_root = unsafe { cstr_required(game_root_utf8, "game_root_utf8") }?;
    let scale = if native_scale_factor.is_finite() && native_scale_factor > 0.0 {
        native_scale_factor as f32
    } else {
        1.0
    };
    let renderer = pollster::block_on(unsafe {
        Renderer::new_from_raw_handles(
            RawDisplayHandle::AppKit(AppKitDisplayHandle::new()),
            RawWindowHandle::AppKit(AppKitWindowHandle::new(view)),
            surface_width.max(1),
            surface_height.max(1),
            scale,
        )
    })?;
    let config = SiglusHostConfig::new(std::path::PathBuf::from(game_root));
    pollster::block_on(SiglusHost::new_with_renderer(config, renderer)).map(Box::new)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn siglus_ios_create(
    ns_view: *mut c_void,
    surface_width: u32,
    surface_height: u32,
    native_scale_factor: f64,
    game_root_utf8: *const c_char,
) -> *mut c_void {
    match unsafe { build_host(ns_view, surface_width, surface_height, native_scale_factor, game_root_utf8) } {
        // 画面范围由 PaperVN 随后调用 siglus_ios_resize_viewport 设置
        Ok(host) => Box::into_raw(host) as *mut c_void,
        Err(e) => {
            eprintln!("[SIGLUS_MAC_ERROR] siglus_ios_create: {e:?}");
            std::ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn siglus_ios_set_native_messagebox_callback(
    handle: *mut c_void,
    callback: Option<SiglusNativeMessageBoxCallback>,
    user_data: *mut c_void,
) {
    if let Some(host) = unsafe { host(handle) } {
        host.set_native_messagebox_callback(callback, user_data);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn siglus_ios_submit_messagebox_result(handle: *mut c_void, request_id: u64, value: i64) {
    if let Some(host) = unsafe { host(handle) } {
        host.submit_native_messagebox_result(request_id, value);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn siglus_ios_step(handle: *mut c_void, dt_ms: u32) -> i32 {
    let Some(host) = (unsafe { host(handle) }) else { return 2 };
    match host.step(default_frame_interval_ms(dt_ms)) {
        Ok(false) => 0,
        Ok(true) => 1,
        Err(err) => {
            eprintln!("[SIGLUS_MAC_ERROR] siglus_ios_step: {err:?}; {}", host.debug_status_summary());
            2
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn siglus_ios_resize_viewport(
    handle: *mut c_void,
    surface_width: u32,
    surface_height: u32,
    viewport_x: u32,
    viewport_y: u32,
    viewport_width: u32,
    viewport_height: u32,
) {
    let Some(host) = (unsafe { host(handle) }) else { return };
    let sf = host.renderer_mut().scale_factor();
    let (logical_w, logical_h) = host.logical_size();
    host.resize_with_logical_viewport(
        surface_width.max(1),
        surface_height.max(1),
        sf,
        logical_w,
        logical_h,
        viewport_x,
        viewport_y,
        viewport_width.max(1),
        viewport_height.max(1),
    );
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn siglus_ios_logical_size(handle: *mut c_void, width_out: *mut u32, height_out: *mut u32) {
    let Some(host) = (unsafe { host(handle) }) else { return };
    let (w, h) = host.logical_size();
    if let Some(out) = unsafe { width_out.as_mut() } {
        *out = w;
    }
    if let Some(out) = unsafe { height_out.as_mut() } {
        *out = h;
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn siglus_ios_touch(handle: *mut c_void, phase: i32, x: f64, y: f64) {
    if let Some(host) = unsafe { host(handle) } {
        host.touch(phase, x, y);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn siglus_ios_text_input(handle: *mut c_void, text_utf8: *const c_char) {
    let Some(host) = (unsafe { host(handle) }) else { return };
    if let Some(text) = unsafe { cstr_opt(text_utf8) } {
        host.text_input(&text);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn siglus_ios_ime_preedit(
    handle: *mut c_void,
    text_utf8: *const c_char,
    cursor_start: i32,
    cursor_end: i32,
) {
    let Some(host) = (unsafe { host(handle) }) else { return };
    if text_utf8.is_null() {
        host.ime_disabled();
        return;
    }
    let text = unsafe { CStr::from_ptr(text_utf8) }.to_string_lossy().into_owned();
    let cursor = (cursor_start >= 0 && cursor_end >= 0).then_some((cursor_start as usize, cursor_end as usize));
    host.ime_preedit(&text, cursor);
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn siglus_ios_key_down(handle: *mut c_void, key_code: i32) {
    if let Some(host) = unsafe { host(handle) } {
        host.key_down_code(key_code);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn siglus_ios_key_up(handle: *mut c_void, key_code: i32) {
    if let Some(host) = unsafe { host(handle) } {
        host.key_up_code(key_code);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn siglus_ios_destroy(handle: *mut c_void) {
    if !handle.is_null() {
        drop(unsafe { Box::from_raw(handle as *mut SiglusHost) });
    }
}

/// 鼠标移到游戏画面的逻辑坐标（不按键也要发，按钮才会高亮）
#[unsafe(no_mangle)]
pub unsafe extern "C" fn papervn_siglus_mouse_move(handle: *mut c_void, x: f64, y: f64) {
    if let Some(host) = unsafe { host(handle) } {
        host.mouse_move(x, y);
    }
}

/// button：0 左键、1 右键、2 中键
#[unsafe(no_mangle)]
pub unsafe extern "C" fn papervn_siglus_mouse_button(handle: *mut c_void, button: i32, pressed: i32) {
    let Some(host) = (unsafe { host(handle) }) else { return };
    let button = match button {
        0 => VmMouseButton::Left,
        1 => VmMouseButton::Right,
        2 => VmMouseButton::Middle,
        _ => return,
    };
    if pressed != 0 { host.mouse_down(button) } else { host.mouse_up(button) }
}

/// delta：和 Windows 的 WHEEL_DELTA 一样，向上滚一格是 120
#[unsafe(no_mangle)]
pub unsafe extern "C" fn papervn_siglus_mouse_wheel(handle: *mut c_void, delta: i32) {
    if let Some(host) = unsafe { host(handle) } {
        host.mouse_wheel(delta);
    }
}
