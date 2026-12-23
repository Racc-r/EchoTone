//! 局域网控制连接的纯状态机。
//!
//! 这一层不直接操作 Socket，也不依赖 Flutter/Dart；它只负责把 TCP 建连、
//! 用户确认、确认帧、拒绝帧、超时和断连等事件收敛成明确的连接阶段。
//! 后续 Dart 的 `ControlSession` 可以逐步把状态迁移和超时判断委托给这里，
//! 避免网络回调、UI 弹窗和重连定时器各自修改同一组布尔值。

// C ABI 函数按约定接收裸指针；安全性由 FFI 调用方和空指针检查保证。
#![allow(clippy::not_unsafe_ptr_arg_deref)]

use std::fmt;

/// 控制连接角色。
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
pub enum ControlRole {
    /// 发起连接的主控端。
    Client = 0,
    /// 接收连接并等待本机用户确认的被控端。
    Host = 1,
}

/// 控制连接生命周期阶段。
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
pub enum ControlPhase {
    Idle = 0,
    /// 已发起 TCP 连接，或 TCP 已建立但尚未收到确认。
    Connecting = 1,
    /// 被控端已收到入站连接，正在等待用户允许/拒绝。
    WaitingConfirmation = 2,
    Accepted = 3,
    Rejected = 4,
    TimedOut = 5,
    Closed = 6,
}

/// 驱动状态机迁移的外部事件。
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
pub enum ControlEvent {
    /// 主控端开始一次连接尝试，并启动确认超时。
    ConnectRequested = 1,
    /// TCP Socket 已建立。
    TcpConnected = 2,
    /// 被控端收到新的入站 TCP 连接。
    IncomingOffer = 3,
    /// 被控端用户点击允许。
    UserAllow = 4,
    /// 被控端用户点击拒绝。
    UserDeny = 5,
    /// 主控端收到 `connection_accepted`。
    AcceptedFrame = 6,
    /// 主控端收到 `connection_rejected`。
    RejectedFrame = 7,
    /// Socket 关闭或出错。
    SocketClosed = 8,
    /// 调用方推进时间；到达截止时间时由状态机产生超时。
    Tick = 9,
}

/// 状态迁移错误。
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ControlStateError {
    /// 当前阶段不允许该事件。
    InvalidTransition,
    /// 句柄或时间参数无效。
    InvalidArgument,
}

impl fmt::Display for ControlStateError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InvalidTransition => write!(f, "invalid control connection transition"),
            Self::InvalidArgument => write!(f, "invalid control connection argument"),
        }
    }
}

/// 默认等待被控端确认的时间，与 Dart 侧 60 秒超时保持一致。
pub const DEFAULT_CLIENT_CONFIRM_TIMEOUT_MS: u64 = 60_000;

/// 被控端确认弹窗的兜底等待时间。正常情况下由用户操作或 Socket 关闭结束；
/// 这里只防止异常回调导致状态永久停留在等待中。
pub const DEFAULT_HOST_CONFIRM_TIMEOUT_MS: u64 = 300_000;

const USER_DENIED_REASON: &str = "用户拒绝连接";
const TIMEOUT_REASON: &str = "等待被控端确认连接超时";
const SOCKET_CLOSED_REASON: &str = "连接已断开";

/// 可序列化/可跨 FFI 传递的控制连接状态。
#[derive(Clone, Debug)]
pub struct ControlConnection {
    role: ControlRole,
    phase: ControlPhase,
    deadline_ms: Option<u64>,
    reason: Option<String>,
}

impl ControlConnection {
    /// 创建一个尚未开始连接的状态机。
    pub fn new(role: ControlRole, now_ms: u64, timeout_ms: u64) -> Self {
        let deadline = if timeout_ms == 0 {
            None
        } else {
            Some(now_ms.saturating_add(timeout_ms))
        };
        Self {
            role,
            phase: ControlPhase::Idle,
            deadline_ms: deadline,
            reason: None,
        }
    }

    pub fn role(&self) -> ControlRole {
        self.role
    }

    pub fn phase(&self) -> ControlPhase {
        self.phase
    }

    pub fn reason(&self) -> Option<&str> {
        self.reason.as_deref()
    }

    pub fn is_terminal(&self) -> bool {
        matches!(
            self.phase,
            ControlPhase::Rejected | ControlPhase::TimedOut | ControlPhase::Closed
        )
    }

    /// 处理一个事件。成功时返回迁移后的阶段。
    pub fn handle(
        &mut self,
        event: ControlEvent,
        now_ms: u64,
        reason: Option<&str>,
    ) -> Result<ControlPhase, ControlStateError> {
        if self.is_terminal() && event != ControlEvent::SocketClosed {
            return Err(ControlStateError::InvalidTransition);
        }

        let next = match (self.phase, event) {
            (ControlPhase::Idle, ControlEvent::ConnectRequested)
                if self.role == ControlRole::Client =>
            {
                ControlPhase::Connecting
            }
            (ControlPhase::Idle, ControlEvent::IncomingOffer) if self.role == ControlRole::Host => {
                self.deadline_ms = Some(now_ms.saturating_add(DEFAULT_HOST_CONFIRM_TIMEOUT_MS));
                ControlPhase::WaitingConfirmation
            }
            (ControlPhase::Connecting, ControlEvent::TcpConnected) => {
                ControlPhase::WaitingConfirmation
            }
            (ControlPhase::WaitingConfirmation, ControlEvent::AcceptedFrame)
                if self.role == ControlRole::Client =>
            {
                self.deadline_ms = None;
                self.reason = None;
                ControlPhase::Accepted
            }
            (ControlPhase::WaitingConfirmation, ControlEvent::UserAllow)
                if self.role == ControlRole::Host =>
            {
                self.deadline_ms = None;
                self.reason = None;
                ControlPhase::Accepted
            }
            (ControlPhase::WaitingConfirmation, ControlEvent::UserDeny)
                if self.role == ControlRole::Host =>
            {
                self.deadline_ms = None;
                self.reason = Some(
                    reason
                        .map(str::trim)
                        .filter(|value| !value.is_empty())
                        .unwrap_or(USER_DENIED_REASON)
                        .to_owned(),
                );
                ControlPhase::Rejected
            }
            (ControlPhase::WaitingConfirmation, ControlEvent::RejectedFrame)
                if self.role == ControlRole::Client =>
            {
                self.deadline_ms = None;
                self.reason = Some(
                    reason
                        .map(str::trim)
                        .filter(|value| !value.is_empty())
                        .unwrap_or("连接已被对方拒绝")
                        .to_owned(),
                );
                ControlPhase::Rejected
            }
            (
                ControlPhase::Connecting | ControlPhase::WaitingConfirmation,
                ControlEvent::SocketClosed,
            ) => {
                self.deadline_ms = None;
                self.reason = Some(SOCKET_CLOSED_REASON.to_owned());
                ControlPhase::Closed
            }
            (ControlPhase::Accepted, ControlEvent::SocketClosed) => {
                self.deadline_ms = None;
                self.reason = Some(SOCKET_CLOSED_REASON.to_owned());
                ControlPhase::Closed
            }
            (ControlPhase::Connecting | ControlPhase::WaitingConfirmation, ControlEvent::Tick)
                if self.deadline_ms.is_some_and(|deadline| now_ms >= deadline) =>
            {
                self.deadline_ms = None;
                self.reason = Some(TIMEOUT_REASON.to_owned());
                ControlPhase::TimedOut
            }
            (ControlPhase::Connecting | ControlPhase::WaitingConfirmation, ControlEvent::Tick) => {
                self.phase
            }
            _ => return Err(ControlStateError::InvalidTransition),
        };

        self.phase = next;
        Ok(next)
    }
}

fn role_from_i32(value: i32) -> Option<ControlRole> {
    match value {
        0 => Some(ControlRole::Client),
        1 => Some(ControlRole::Host),
        _ => None,
    }
}

fn event_from_i32(value: i32) -> Option<ControlEvent> {
    match value {
        1 => Some(ControlEvent::ConnectRequested),
        2 => Some(ControlEvent::TcpConnected),
        3 => Some(ControlEvent::IncomingOffer),
        4 => Some(ControlEvent::UserAllow),
        5 => Some(ControlEvent::UserDeny),
        6 => Some(ControlEvent::AcceptedFrame),
        7 => Some(ControlEvent::RejectedFrame),
        8 => Some(ControlEvent::SocketClosed),
        9 => Some(ControlEvent::Tick),
        _ => None,
    }
}

/// 创建控制连接状态机。`timeout_ms=0` 时使用默认 60 秒客户端超时。
#[no_mangle]
pub extern "C" fn rc_control_create(
    role: i32,
    now_ms: u64,
    timeout_ms: u64,
) -> *mut ControlConnection {
    let Some(role) = role_from_i32(role) else {
        return std::ptr::null_mut();
    };
    let timeout_ms = if timeout_ms == 0 {
        DEFAULT_CLIENT_CONFIRM_TIMEOUT_MS
    } else {
        timeout_ms
    };
    Box::into_raw(Box::new(ControlConnection::new(role, now_ms, timeout_ms)))
}

/// 释放状态机句柄。空指针安全。
#[no_mangle]
pub extern "C" fn rc_control_destroy(handle: *mut ControlConnection) {
    if !handle.is_null() {
        unsafe {
            drop(Box::from_raw(handle));
        }
    }
}

/// 返回当前阶段；句柄为空返回 -1。
#[no_mangle]
pub extern "C" fn rc_control_phase(handle: *const ControlConnection) -> i32 {
    let Some(state) = (unsafe { handle.as_ref() }) else {
        return -1;
    };
    state.phase as i32
}

/// 驱动一个事件。成功返回新的阶段，参数或迁移非法返回负值。
///
/// `reason_ptr`/`reason_len` 可用于拒绝原因；不需要时传空指针和 0。
#[no_mangle]
pub extern "C" fn rc_control_handle(
    handle: *mut ControlConnection,
    event: i32,
    now_ms: u64,
    reason_ptr: *const u8,
    reason_len: usize,
) -> i32 {
    let Some(state) = (unsafe { handle.as_mut() }) else {
        return -1;
    };
    let Some(event) = event_from_i32(event) else {
        return -2;
    };
    let reason = if reason_ptr.is_null() || reason_len == 0 {
        None
    } else {
        let bytes = unsafe { std::slice::from_raw_parts(reason_ptr, reason_len) };
        Some(String::from_utf8_lossy(bytes).into_owned())
    };

    match state.handle(event, now_ms, reason.as_deref()) {
        Ok(phase) => phase as i32,
        Err(_) => -3,
    }
}

/// 拷贝当前拒绝/超时/断连原因到调用方缓冲区。
///
/// 返回值：
/// - `>=0`：写入的字节数；
/// - `-1`：句柄为空；
/// - `-2`：输出缓冲区不足，所需长度作为正数返回值的绝对值不可直接取得，
///   调用方可先传 `out=null, capacity=0` 查询长度。
#[no_mangle]
pub extern "C" fn rc_control_reason(
    handle: *const ControlConnection,
    out: *mut u8,
    capacity: usize,
) -> i32 {
    let Some(state) = (unsafe { handle.as_ref() }) else {
        return -1;
    };
    let Some(reason) = state.reason() else {
        return 0;
    };
    let bytes = reason.as_bytes();
    if out.is_null() || capacity == 0 {
        return bytes.len() as i32;
    }
    if capacity < bytes.len() {
        return -2;
    }
    let destination = unsafe { std::slice::from_raw_parts_mut(out, capacity) };
    destination[..bytes.len()].copy_from_slice(bytes);
    bytes.len() as i32
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn client_accept_flow_reaches_accepted() {
        let mut state = ControlConnection::new(ControlRole::Client, 1_000, 60_000);
        assert_eq!(
            state.handle(ControlEvent::ConnectRequested, 1_000, None),
            Ok(ControlPhase::Connecting)
        );
        assert_eq!(
            state.handle(ControlEvent::TcpConnected, 1_100, None),
            Ok(ControlPhase::WaitingConfirmation)
        );
        assert_eq!(
            state.handle(ControlEvent::AcceptedFrame, 2_000, None),
            Ok(ControlPhase::Accepted)
        );
        assert!(!state.is_terminal());
    }

    #[test]
    fn client_times_out_at_deadline() {
        let mut state = ControlConnection::new(ControlRole::Client, 0, 60_000);
        state
            .handle(ControlEvent::ConnectRequested, 0, None)
            .unwrap();
        state.handle(ControlEvent::TcpConnected, 10, None).unwrap();

        assert_eq!(
            state.handle(ControlEvent::Tick, 59_999, None),
            Ok(ControlPhase::WaitingConfirmation)
        );
        assert_eq!(
            state.handle(ControlEvent::Tick, 60_000, None),
            Ok(ControlPhase::TimedOut)
        );
        assert_eq!(state.reason(), Some(TIMEOUT_REASON));
        assert!(state.is_terminal());
    }

    #[test]
    fn host_allow_and_deny_are_terminal() {
        let mut allowed = ControlConnection::new(ControlRole::Host, 0, 0);
        allowed
            .handle(ControlEvent::IncomingOffer, 100, None)
            .unwrap();
        assert_eq!(
            allowed.handle(ControlEvent::UserAllow, 200, None),
            Ok(ControlPhase::Accepted)
        );

        let mut denied = ControlConnection::new(ControlRole::Host, 0, 0);
        denied
            .handle(ControlEvent::IncomingOffer, 100, None)
            .unwrap();
        assert_eq!(
            denied.handle(ControlEvent::UserDeny, 200, Some("稍后再试")),
            Ok(ControlPhase::Rejected)
        );
        assert_eq!(denied.reason(), Some("稍后再试"));
    }

    #[test]
    fn rejection_reason_is_preserved_and_late_events_are_rejected() {
        let mut state = ControlConnection::new(ControlRole::Client, 0, 60_000);
        state
            .handle(ControlEvent::ConnectRequested, 0, None)
            .unwrap();
        state.handle(ControlEvent::TcpConnected, 1, None).unwrap();
        state
            .handle(ControlEvent::RejectedFrame, 2, Some("already_connected"))
            .unwrap();

        assert_eq!(state.phase(), ControlPhase::Rejected);
        assert_eq!(state.reason(), Some("already_connected"));
        assert_eq!(
            state.handle(ControlEvent::AcceptedFrame, 3, None),
            Err(ControlStateError::InvalidTransition)
        );
    }

    #[test]
    fn socket_close_before_accept_is_closed() {
        let mut state = ControlConnection::new(ControlRole::Client, 0, 60_000);
        state
            .handle(ControlEvent::ConnectRequested, 0, None)
            .unwrap();
        assert_eq!(
            state.handle(ControlEvent::SocketClosed, 100, None),
            Ok(ControlPhase::Closed)
        );
        assert_eq!(state.reason(), Some(SOCKET_CLOSED_REASON));
    }
}
