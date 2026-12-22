use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;

/// 输出帧队列上限：解码前缓冲满时丢弃最旧帧，避免生产者积压导致内存持续增长。
const MAX_FRAMES: usize = 30;
/// 重组器允许同时等待的分片帧序号上限；超出后淘汰最旧的未完成帧。
const MAX_PENDING_SEQUENCES: usize = 16;
/// 已重组完成、等待交给解码器的帧上限。
const MAX_READY_FRAMES: usize = 16;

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

/// 一帧已重组完成的画面数据；Rust 队列只负责有界缓冲与最旧帧淘汰。
struct QueuedFrame {
    sequence: u64,
    timestamp_ms: u64,
    payload: Vec<u8>,
}

/// 解码前有界帧队列。满员时从队首丢弃最旧帧，新帧进入队尾；背压策略为
/// “保最新、丢最旧”，不在 Rust 侧阻塞生产者。
struct FrameQueue {
    deque: VecDeque<QueuedFrame>,
}

impl FrameQueue {
    fn new() -> Self {
        Self {
            deque: VecDeque::new(),
        }
    }

    fn len(&self) -> usize {
        self.deque.len()
    }

    fn push(&mut self, frame: QueuedFrame) -> usize {
        if self.deque.len() >= MAX_FRAMES {
            self.deque.pop_front();
        }
        self.deque.push_back(frame);
        self.deque.len()
    }

    fn peek(&self) -> Option<&QueuedFrame> {
        self.deque.front()
    }

    fn pop(&mut self) -> Option<QueuedFrame> {
        self.deque.pop_front()
    }

    fn clear(&mut self) {
        self.deque.clear();
    }
}

static FRAME_QUEUE: Mutex<Option<FrameQueue>> = Mutex::new(None);
static CAPTURE_ACTIVE: AtomicBool = AtomicBool::new(false);

fn frame_queue() -> &'static Mutex<Option<FrameQueue>> {
    &FRAME_QUEUE
}

/// 通知 Rust 帧入口当前采集/解码会话是否仍有效。停止后到达的迟到帧直接丢弃。
#[no_mangle]
pub extern "C" fn rc_set_capture_active(active: i32) {
    CAPTURE_ACTIVE.store(active != 0, Ordering::Relaxed);
}

#[no_mangle]
pub extern "C" fn rc_capture_is_active() -> i32 {
    CAPTURE_ACTIVE.load(Ordering::Relaxed) as i32
}

#[no_mangle]
pub extern "C" fn rc_push_frame(data: *const u8, len: usize) -> i32 {
    push_frame_inner(data, len, 0, 0)
}

/// 携带帧序号与采集时间戳（毫秒）的入队接口；旧的 `rc_push_frame` 签名保持不变。
#[no_mangle]
pub extern "C" fn rc_push_frame_meta(
    data: *const u8,
    len: usize,
    sequence: u64,
    timestamp_ms: u64,
) -> i32 {
    push_frame_inner(data, len, sequence, timestamp_ms)
}

fn push_frame_inner(
    data: *const u8,
    len: usize,
    sequence: u64,
    timestamp_ms: u64,
) -> i32 {
    if data.is_null() || len == 0 {
        return 0;
    }
    if !CAPTURE_ACTIVE.load(Ordering::Relaxed) {
        return 0;
    }
    let slice = unsafe { std::slice::from_raw_parts(data, len) };
    let frame = QueuedFrame {
        sequence,
        timestamp_ms,
        payload: slice.to_vec(),
    };

    let mut guard = frame_queue().lock().unwrap();
    let queue = guard.get_or_insert_with(FrameQueue::new);
    queue.push(frame) as i32
}

#[no_mangle]
pub extern "C" fn rc_frame_count() -> i32 {
    let guard = frame_queue().lock().unwrap();
    guard.as_ref().map(|q| q.len() as i32).unwrap_or(0)
}

/// 查看队首帧元信息，不移除帧。返回 1 表示有帧，0 表示队列为空。
#[no_mangle]
pub extern "C" fn rc_next_frame_info(
    sequence_out: *mut u64,
    timestamp_out: *mut u64,
    len_out: *mut usize,
) -> i32 {
    let guard = frame_queue().lock().unwrap();
    let Some(front) = guard.as_ref().and_then(|q| q.peek()) else {
        return 0;
    };
    if !sequence_out.is_null() {
        unsafe { *sequence_out = front.sequence };
    }
    if !timestamp_out.is_null() {
        unsafe { *timestamp_out = front.timestamp_ms };
    }
    if !len_out.is_null() {
        unsafe { *len_out = front.payload.len() };
    }
    1
}

/// 移除队首帧并拷贝载荷到 `payload_out`。返回载荷长度；队列为空返回 -1，
/// 缓冲区容量不足返回 -2（帧仍保留在队首，调用方可扩容后重试）。
#[no_mangle]
pub extern "C" fn rc_dispatch_frame(
    payload_out: *mut u8,
    capacity: usize,
) -> i32 {
    let mut guard = frame_queue().lock().unwrap();
    let Some(frame) = guard.as_mut().and_then(|q| q.pop()) else {
        return -1;
    };
    if capacity < frame.payload.len() {
        // 容量不足时把帧放回队首，避免重试前丢失。
        if let Some(queue) = guard.as_mut() {
            queue.deque.push_front(frame);
        }
        return -2;
    }
    if !payload_out.is_null() && !frame.payload.is_empty() {
        let destination = unsafe { std::slice::from_raw_parts_mut(payload_out, capacity) };
        destination[..frame.payload.len()].copy_from_slice(&frame.payload);
    }
    frame.payload.len() as i32
}

#[no_mangle]
pub extern "C" fn rc_frame_queue_clear() {
    if let Ok(mut guard) = frame_queue().lock() {
        if let Some(queue) = guard.as_mut() {
            queue.clear();
        }
    }
}

/// 等待重组的某一帧分片槽位。
struct PendingFrame {
    part_count: u32,
    width: i32,
    height: i32,
    codec: String,
    parts: Vec<Option<Vec<u8>>>,
}

/// 重组完成、等待派发的帧。
struct ReadyFrame {
    sequence: u64,
    width: i32,
    height: i32,
    codec: String,
    payload: Vec<u8>,
}

enum AddResult {
    Incomplete,
    Ready,
    Invalid,
}

/// 分片槽位重组器：按帧序号缓存分片，槽位补齐后拼接完整载荷。
struct FrameReassembler {
    pending: HashMap<u64, PendingFrame>,
    order: VecDeque<u64>,
    ready: VecDeque<ReadyFrame>,
}

impl FrameReassembler {
    fn new() -> Self {
        Self {
            pending: HashMap::new(),
            order: VecDeque::new(),
            ready: VecDeque::new(),
        }
    }

    fn reset(&mut self) {
        self.pending.clear();
        self.order.clear();
        self.ready.clear();
    }

    fn add(
        &mut self,
        sequence: u64,
        part_index: u32,
        part_count: u32,
        width: i32,
        height: i32,
        codec: String,
        payload: Vec<u8>,
    ) -> AddResult {
        if part_count == 0 || part_index >= part_count {
            return AddResult::Invalid;
        }

        if !self.pending.contains_key(&sequence) {
            // 超出待重组序号上限时淘汰最旧的未完成帧。
            if self.pending.len() >= MAX_PENDING_SEQUENCES {
                if let Some(oldest) = self.order.pop_front() {
                    self.pending.remove(&oldest);
                }
            }
            self.order.push_back(sequence);
            self.pending.insert(
                sequence,
                PendingFrame {
                    part_count,
                    width,
                    height,
                    codec: codec.clone(),
                    parts: vec![None; part_count as usize],
                },
            );
        }

        let Some(pending) = self.pending.get_mut(&sequence) else {
            return AddResult::Invalid;
        };
        pending.width = width;
        pending.height = height;
        pending.codec = codec;
        if pending.part_count != part_count || pending.parts.len() != part_count as usize {
            pending.parts = vec![None; part_count as usize];
        }
        pending.parts[part_index as usize] = Some(payload);

        let complete = pending.parts.iter().all(|part| part.is_some());
        if !complete {
            return AddResult::Incomplete;
        }

        let assembled = pending
            .parts
            .iter()
            .flat_map(|part| part.as_ref().unwrap().iter().copied())
            .collect::<Vec<u8>>();
        let width = pending.width;
        let height = pending.height;
        let codec = pending.codec.clone();
        self.pending.remove(&sequence);
        if let Some(index) = self.order.iter().position(|item| *item == sequence) {
            self.order.remove(index);
        }

        self.ready.push_back(ReadyFrame {
            sequence,
            width,
            height,
            codec,
            payload: assembled,
        });
        if self.ready.len() > MAX_READY_FRAMES {
            self.ready.pop_front();
        }
        AddResult::Ready
    }

    fn pop(&mut self) -> Option<ReadyFrame> {
        self.ready.pop_front()
    }
}

static REASSEMBLER: Mutex<Option<FrameReassembler>> = Mutex::new(None);

fn reassembler() -> &'static Mutex<Option<FrameReassembler>> {
    &REASSEMBLER
}

/// 加入一片分片。返回 0 表示未补齐，1 表示完整帧已就绪，-1 表示参数无效。
#[no_mangle]
pub extern "C" fn rc_reassembler_add(
    sequence: u64,
    part_index: u32,
    part_count: u32,
    width: i32,
    height: i32,
    codec_ptr: *const u8,
    codec_len: usize,
    payload_ptr: *const u8,
    payload_len: usize,
) -> i32 {
    let codec = if codec_ptr.is_null() || codec_len == 0 {
        String::new()
    } else {
        let codec_bytes = unsafe { std::slice::from_raw_parts(codec_ptr, codec_len) };
        String::from_utf8_lossy(codec_bytes).into_owned()
    };
    let payload = if payload_ptr.is_null() || payload_len == 0 {
        Vec::new()
    } else {
        unsafe { std::slice::from_raw_parts(payload_ptr, payload_len) }.to_vec()
    };

    let mut guard = reassembler().lock().unwrap();
    let state = guard.get_or_insert_with(FrameReassembler::new);
    match state.add(
        sequence,
        part_index,
        part_count,
        width,
        height,
        codec,
        payload,
    ) {
        AddResult::Incomplete => 0,
        AddResult::Ready => 1,
        AddResult::Invalid => -1,
    }
}

/// 查看队首已就绪帧的元信息与载荷长度，不移除帧。返回 1 表示有帧，0 表示无帧。
#[no_mangle]
pub extern "C" fn rc_reassembler_next(
    sequence_out: *mut u64,
    width_out: *mut i32,
    height_out: *mut i32,
    codec_out: *mut u8,
    codec_capacity: usize,
    len_out: *mut usize,
) -> i32 {
    let guard = reassembler().lock().unwrap();
    let Some(frame) = guard.as_ref().and_then(|state| state.ready.front()) else {
        return 0;
    };
    if !sequence_out.is_null() {
        unsafe { *sequence_out = frame.sequence };
    }
    if !width_out.is_null() {
        unsafe { *width_out = frame.width };
    }
    if !height_out.is_null() {
        unsafe { *height_out = frame.height };
    }
    if !codec_out.is_null() && codec_capacity > 0 {
        let codec_bytes = frame.codec.as_bytes();
        let copy_len = codec_bytes.len().min(codec_capacity);
        let destination = unsafe { std::slice::from_raw_parts_mut(codec_out, codec_capacity) };
        destination[..copy_len].copy_from_slice(&codec_bytes[..copy_len]);
    }
    if !len_out.is_null() {
        unsafe { *len_out = frame.payload.len() };
    }
    1
}

/// 取出队首已就绪帧并拷贝载荷。返回载荷长度；无帧返回 -1，缓冲区不足返回 -2。
#[no_mangle]
pub extern "C" fn rc_reassembler_dispatch(
    payload_out: *mut u8,
    payload_capacity: usize,
) -> i32 {
    let mut guard = reassembler().lock().unwrap();
    let Some(frame) = guard.as_mut().and_then(|state| state.pop()) else {
        return -1;
    };
    if payload_capacity < frame.payload.len() {
        if let Some(state) = guard.as_mut() {
            state.ready.push_front(frame);
        }
        return -2;
    }
    if !payload_out.is_null() && !frame.payload.is_empty() {
        let destination =
            unsafe { std::slice::from_raw_parts_mut(payload_out, payload_capacity) };
        destination[..frame.payload.len()].copy_from_slice(&frame.payload);
    }
    frame.payload.len() as i32
}

#[no_mangle]
pub extern "C" fn rc_reassembler_reset() {
    if let Ok(mut guard) = reassembler().lock() {
        if let Some(state) = guard.as_mut() {
            state.reset();
        }
    }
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

/// 取出队首触控事件；无事件返回 0，成功返回 1。
#[no_mangle]
pub extern "C" fn rc_pop_touch(
    action_out: *mut i32,
    x_out: *mut f64,
    y_out: *mut f64,
) -> i32 {
    let mut guard = TOUCH_EVENTS.lock().unwrap();
    let Some(event) = guard.pop_front() else {
        return 0;
    };
    if !action_out.is_null() {
        unsafe { *action_out = event.action };
    }
    if !x_out.is_null() {
        unsafe { *x_out = event.x };
    }
    if !y_out.is_null() {
        unsafe { *y_out = event.y };
    }
    1
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bounded_queue_drops_oldest_when_full() {
        let mut queue = FrameQueue::new();
        for sequence in 0..(MAX_FRAMES as u64 + 5) {
            queue.push(QueuedFrame {
                sequence,
                timestamp_ms: sequence,
                payload: vec![sequence as u8],
            });
        }
        assert_eq!(queue.len(), MAX_FRAMES);
        let front = queue.pop().expect("queue should not be empty");
        // 最先入队的 5 帧已被淘汰，队首应为序号 5。
        assert_eq!(front.sequence, 5);
    }

    #[test]
    fn queue_preserves_sequence_and_timestamp() {
        let mut queue = FrameQueue::new();
        queue.push(QueuedFrame {
            sequence: 42,
            timestamp_ms: 1_700_000_000_000,
            payload: b"echo-frame".to_vec(),
        });
        let frame = queue.pop().expect("frame present");
        assert_eq!(frame.sequence, 42);
        assert_eq!(frame.timestamp_ms, 1_700_000_000_000);
        assert_eq!(frame.payload, b"echo-frame".to_vec());
    }

    #[test]
    fn reassembles_complete_ordered_parts() {
        let mut reassembler = FrameReassembler::new();
        let payload = (0..100u8).collect::<Vec<u8>>();
        let chunk_size = 40;
        let part_count = (payload.len() + chunk_size - 1) / chunk_size;

        for index in 0..part_count {
            let start = index * chunk_size;
            let end = (start + chunk_size).min(payload.len());
            let result = reassembler.add(
                7,
                index as u32,
                part_count as u32,
                1080,
                1920,
                "h264".to_string(),
                payload[start..end].to_vec(),
            );
            if index + 1 == part_count {
                assert!(matches!(result, AddResult::Ready));
            } else {
                assert!(matches!(result, AddResult::Incomplete));
            }
        }

        let frame = reassembler.pop().expect("reassembled frame ready");
        assert_eq!(frame.sequence, 7);
        assert_eq!(frame.width, 1080);
        assert_eq!(frame.height, 1920);
        assert_eq!(frame.codec, "h264");
        assert_eq!(frame.payload, payload);
    }

    #[test]
    fn reassembles_out_of_order_parts() {
        let mut reassembler = FrameReassembler::new();
        let payload = (0..50u8).collect::<Vec<u8>>();
        let part_count = 3;
        let order = [1, 2, 0];

        for (insert_index, part_index) in order.iter().enumerate() {
            let start = part_index * 20;
            let end = (start + 20).min(payload.len());
            let result = reassembler.add(
                12,
                *part_index as u32,
                part_count,
                640,
                480,
                "h264".to_string(),
                payload[start..end].to_vec(),
            );
            if insert_index + 1 == order.len() {
                assert!(matches!(result, AddResult::Ready));
            } else {
                assert!(matches!(result, AddResult::Incomplete));
            }
        }

        let frame = reassembler.pop().expect("frame ready");
        assert_eq!(frame.payload, payload);
    }

    #[test]
    fn missing_part_keeps_frame_pending_until_reset() {
        let mut reassembler = FrameReassembler::new();
        let _ = reassembler.add(1, 0, 3, 320, 240, "h264".to_string(), vec![1]);
        let second = reassembler.add(
            1,
            1,
            3,
            320,
            240,
            "h264".to_string(),
            vec![2],
        );
        assert!(matches!(second, AddResult::Incomplete));
        assert!(reassembler.pop().is_none());

        reassembler.reset();
        let after_reset = reassembler.add(
            2,
            0,
            1,
            320,
            240,
            "h264".to_string(),
            vec![9],
        );
        assert!(matches!(after_reset, AddResult::Ready));
        assert!(reassembler.pop().is_some());
    }

    #[test]
    fn reassembler_rejects_invalid_part_index() {
        let mut reassembler = FrameReassembler::new();
        let result = reassembler.add(
            1,
            3,
            2,
            320,
            240,
            "h264".to_string(),
            vec![1],
        );
        assert!(matches!(result, AddResult::Invalid));
    }

    #[test]
    fn reassembler_evicts_oldest_pending_overflow() {
        let mut reassembler = FrameReassembler::new();
        for sequence in 0..(MAX_PENDING_SEQUENCES as u64 + 3) {
            let result = reassembler.add(
                sequence,
                0,
                2,
                320,
                240,
                "h264".to_string(),
                vec![sequence as u8],
            );
            assert!(matches!(result, AddResult::Incomplete));
        }
        assert!(reassembler.pending.len() <= MAX_PENDING_SEQUENCES);
    }

    #[test]
    fn capture_gate_drops_late_frames_after_stop() {
        rc_set_capture_active(0);
        let payload = [1_u8, 2, 3];
        assert_eq!(
            push_frame_inner(payload.as_ptr(), payload.len(), 1, 1),
            0
        );

        rc_set_capture_active(1);
        assert!(push_frame_inner(payload.as_ptr(), payload.len(), 2, 2) > 0);
        rc_set_capture_active(0);
        rc_frame_queue_clear();
    }
}
