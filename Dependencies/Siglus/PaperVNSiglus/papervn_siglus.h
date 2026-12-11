#ifndef PAPERVN_SIGLUS_H
#define PAPERVN_SIGLUS_H

#include <stdint.h>
#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif
#include "siglus.h"

#ifdef __cplusplus
extern "C" {
#endif

/* 0：不需要密钥或 key.toml 里的密钥可用；1：缺少可用的密钥（siglus_ios_create 会暴力推算很久）；2：文件无效。 */
int32_t papervn_siglus_key_status(const char *project_dir_utf8);

/* siglus_rs 的 ios_host.rs 导出但 siglus.h 没有声明的按键接口（Windows 虚拟键码，例如 0x1B Esc、0x11 Ctrl）。 */
void siglus_ios_key_down(void *handle, int32_t key_code);
void siglus_ios_key_up(void *handle, int32_t key_code);

#if defined(__APPLE__) && !TARGET_OS_IPHONE
/* macOS：PaperVN 自己的宿主（src/mac_host.rs）。接口和 siglus.h 里 iOS 版的 siglus_ios_* 相同，
 * ui_view 换成 CAMetalLayer 做图层的 NSView。 */
void *siglus_ios_create(void *ns_view, uint32_t surface_width, uint32_t surface_height,
                        double native_scale_factor, const char *game_root_utf8);
void siglus_ios_resize_viewport(void *handle, uint32_t surface_width, uint32_t surface_height,
                                uint32_t viewport_x, uint32_t viewport_y,
                                uint32_t viewport_width, uint32_t viewport_height);
void siglus_ios_logical_size(void *handle, uint32_t *width_out, uint32_t *height_out);
void siglus_ios_set_native_messagebox_callback(void *handle, siglus_native_messagebox_callback_t callback,
                                               void *user_data);
void siglus_ios_submit_messagebox_result(void *handle, uint64_t request_id, int64_t value);
int32_t siglus_ios_step(void *handle, uint32_t dt_ms);
void siglus_ios_touch(void *handle, int32_t phase, double x_points, double y_points);
void siglus_ios_text_input(void *handle, const char *text_utf8);
void siglus_ios_ime_preedit(void *handle, const char *text_utf8, int32_t cursor_start, int32_t cursor_end);
void siglus_ios_destroy(void *handle);
/* 鼠标（游戏画面的逻辑坐标）。button：0 左键、1 右键、2 中键；wheel 向上一格是 120。 */
void papervn_siglus_mouse_move(void *handle, double x, double y);
void papervn_siglus_mouse_button(void *handle, int32_t button, int32_t pressed);
void papervn_siglus_mouse_wheel(void *handle, int32_t delta);
#endif

#ifdef __cplusplus
}
#endif

#endif
