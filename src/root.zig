//! `z-dom` — Pure-Zig 0.17 WHATWG DOM Engine composing `libzhtml` + `libzcss`
//! via C-ABI (0 C dependencies, zero-libc static builds).

pub const ffi = @import("ffi.zig");
pub const selectors = @import("selectors.zig");
pub const style = @import("style.zig");
pub const events = @import("events.zig");
pub const document = @import("document.zig");

pub const Document = document.Document;
pub const Node = document.Node;
pub const Namespace = document.Namespace;
pub const MediaEnv = style.MediaEnv;
pub const Color = style.Color;
pub const ComputedStyle = style.ComputedStyle;
pub const Event = events.Event;
pub const EventPhase = events.EventPhase;
pub const EventCallback = events.EventCallback;

pub const version = "0.1.0";
pub const abi_version: u32 = 1;
