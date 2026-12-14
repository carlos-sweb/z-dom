//! `z-dom` — Pure-Zig 0.17 WHATWG DOM Engine composing `libzhtml` + `libzcss`
//! via C-ABI (0 C dependencies, zero-libc static builds).

pub const ffi = @import("ffi.zig");
pub const selectors = @import("selectors.zig");
pub const style = @import("style.zig");
pub const events = @import("events.zig");
pub const observer = @import("observer.zig");
pub const state = @import("state.zig");
pub const css_decl = @import("css_decl.zig");
pub const shadow = @import("shadow.zig");
pub const range = @import("range.zig");
pub const document = @import("document.zig");

pub const Document = document.Document;
pub const Node = document.Node;
pub const Namespace = document.Namespace;
pub const TreeError = document.TreeError;
pub const InsertPosition = document.InsertPosition;
pub const DocumentPosition = document.DocumentPosition;
pub const MediaEnv = style.MediaEnv;
pub const Color = style.Color;
pub const ComputedStyle = style.ComputedStyle;
pub const Event = events.Event;
pub const EventPhase = events.EventPhase;
pub const EventCallback = events.EventCallback;
pub const ListenerOptions = events.ListenerOptions;
pub const AbortSignal = events.AbortSignal;
pub const ReadyState = document.ReadyState;
pub const MutationKind = observer.MutationKind;
pub const MutationObserverInit = observer.MutationObserverInit;
pub const MutationRecord = observer.MutationRecord;
pub const MutationCallback = observer.MutationCallback;
pub const StateFlag = state.StateFlag;
pub const ShadowMode = shadow.ShadowMode;
pub const ShadowRoot = shadow.ShadowRoot;
pub const Range = range.Range;

pub const version = "1.0.0";
pub const abi_version: u32 = 1;
