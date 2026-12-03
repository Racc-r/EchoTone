use std::collections::{HashSet, VecDeque};
use std::sync::Mutex;

static FRAME_QUEUE: Mutex<Option<VecDeque<Vec<u8>>>> = Mutex::new(None);
const MAX_FRAMES: usize = 30;

/// 底栏胶囊拖动平滑状态。Rust 侧只保存上一次指针位置并做 EMA 平滑，
/// Dart 每帧只取平滑后的坐标，避免在 UI 线程叠加额外三角函数或多次遍历。
static NAV_STATE: Mutex<Option<NavState>> = Mutex::new(None);

struct NavState {
    last: f64,
    smooth: f64,
}

static PEER_KEYS: Mutex<Option<HashSet<(String, u16)>>> = Mutex::new(None);
static MESSAGE_ID: Mutex<u64> = Mutex::new(0);

#[no_mangle]
pub extern "C" fn rc_nav_reset() {
    if let Ok(mut guard) = NAV_STATE.lock() {
        *guard = None;
    }
}

#[no_mangle]
pub extern "C" fn rc_nav_push_position(x: f64) -> f64 {
    let mut guard = NAV_STATE.lock().unwrap();
    match guard.as_mut() {
        Some(state) => {
            state.last = x;
            state.smooth = 0.35 * x + 0.65 * state.smooth;
            state.smooth
        }
        None => {
            *guard = Some(NavState { last: x, smooth: x });
            x
        }
    }
}

#[no_mangle]
pub extern "C" fn rc_peer_seen(
    host_ptr: *const u8,
    host_len: usize,
    port: u16,
) -> i32 {
    if host_ptr.is_null() || host_len == 0 {
        return 0;
    }
    let host_bytes = unsafe { std::slice::from_raw_parts(host_ptr, host_len) };
    let host = match String::from_utf8(host_bytes.to_vec()) {
        Ok(value) => value,
        Err(_) => return 0,
    };
    let mut guard = PEER_KEYS.lock().unwrap();
    let set = guard.get_or_insert_with(HashSet::new);
    if set.insert((host, port)) {
        1
    } else {
        0
    }
}

#[no_mangle]
pub extern "C" fn rc_peer_clear() {
    if let Ok(mut guard) = PEER_KEYS.lock() {
        if let Some(set) = guard.as_mut() {
            set.clear();
        }
    }
}

#[no_mangle]
pub extern "C" fn rc_next_message_id() -> i64 {
    let mut guard = MESSAGE_ID.lock().unwrap();
    *guard += 1;
    *guard as i64
}

fn queue() -> &'static Mutex<Option<VecDeque<Vec<u8>>>> {
    &FRAME_QUEUE
}

/// Flutter 通过 dart:ffi 调用 Rust 暴露的 C ABI 函数。
/// FFI 只绑定静态导出的 C 符号；Rust 内部负责帧队列、后续编码辅助与缓冲压缩。
#[no_mangle]
pub extern "C" fn rc_push_frame(data: *const u8, len: usize) -> i32 {
    if data.is_null() || len == 0 {
        return 0;
    }
    let slice = unsafe { std::slice::from_raw_parts(data, len) };
    let frame = slice.to_vec();

    let mut guard = queue().lock().unwrap();
    let deque = guard.get_or_insert_with(VecDeque::new);
    if deque.len() >= MAX_FRAMES {
        deque.pop_front();
    }
    deque.push_back(frame);
    deque.len() as i32
}

#[no_mangle]
pub extern "C" fn rc_frame_count() -> i32 {
    let guard = queue().lock().unwrap();
    guard.as_ref().map(|d| d.len() as i32).unwrap_or(0)
}

/// 触控事件队列占位：后续把远端 MotionEvent 序列化后交给 Rust 做顺序与去重缓冲。
static TOUCH_EVENTS: Mutex<VecDeque<TouchEvent>> = Mutex::new(VecDeque::new());
const MAX_TOUCH_EVENTS: usize = 120;

#[derive(Clone, Copy)]
struct TouchEvent {
    action: i32,
    x: f64,
    y: f64,
}

#[no_mangle]
pub extern "C" fn rc_push_touch(action: i32, x: f64, y: f64) -> i32 {
    let mut guard = TOUCH_EVENTS.lock().unwrap();
    if guard.len() >= MAX_TOUCH_EVENTS {
        guard.pop_front();
    }
    guard.push_back(TouchEvent { action, x, y });
    guard.len() as i32
}

#[no_mangle]
pub extern "C" fn rc_touch_count() -> i32 {
    TOUCH_EVENTS.lock().unwrap().len() as i32
}
