//! WHATWG DOM §2.9 `EventTarget` implementation:
//! Capture -> At-Target -> Bubble propagation (including `window` target),
//! `once`, `passive`, `AbortSignal`, `stopPropagation`,
//! `stopImmediatePropagation`, `preventDefault`, and `composedPath`.

const std = @import("std");
const ffi = @import("ffi.zig");

pub const Node = ffi.ZHtmlNode;

pub const EventPhase = enum(u8) {
    none = 0,
    capturing = 1,
    at_target = 2,
    bubbling = 3,
};

pub const AbortSignal = struct {
    aborted: bool = false,

    pub fn abort(self: *AbortSignal) void {
        self.aborted = true;
    }

    pub fn isAborted(self: *const AbortSignal) bool {
        return self.aborted;
    }
};

pub const ListenerOptions = struct {
    capture: bool = false,
    once: bool = false,
    passive: bool = false,
    signal: ?*const AbortSignal = null,
};

pub const Event = extern struct {
    type_ptr: [*]const u8,
    type_len: usize,
    target: ?*Node = null,
    current_target: ?*Node = null,
    phase: u8 = 0,
    bubbles: bool = true,
    cancelable: bool = true,
    default_prevented: bool = false,
    propagation_stopped: bool = false,
    immediate_stopped: bool = false,
    in_passive_listener: bool = false,
    is_trusted: bool = false,
    composed: bool = false,
    time_stamp: f64 = 0,

    pub fn typeSlice(self: *const Event) []const u8 {
        if (self.type_len == 0) return "";
        return self.type_ptr[0..self.type_len];
    }

    pub fn stopPropagation(self: *Event) void {
        self.propagation_stopped = true;
    }

    pub fn stopImmediatePropagation(self: *Event) void {
        self.propagation_stopped = true;
        self.immediate_stopped = true;
    }

    pub fn preventDefault(self: *Event) void {
        if (self.cancelable and !self.in_passive_listener) {
            self.default_prevented = true;
        }
    }
};

pub const EventCallback = *const fn (event: *Event, user_ctx: ?*anyopaque) callconv(.c) void;

const Listener = struct {
    id: u64,
    node: *Node,
    event_type: []u8,
    callback: EventCallback,
    user_ctx: ?*anyopaque,
    capture: bool,
    once: bool,
    passive: bool,
    signal: ?*const AbortSignal,
};

pub const EventRegistry = struct {
    allocator: std.mem.Allocator,
    listeners: std.ArrayList(Listener) = .empty,
    next_id: u64 = 1,

    pub fn init(allocator: std.mem.Allocator) EventRegistry {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *EventRegistry) void {
        for (self.listeners.items) |l| self.allocator.free(l.event_type);
        self.listeners.deinit(self.allocator);
        self.* = undefined;
    }

    pub fn addEventListener(
        self: *EventRegistry,
        node: *Node,
        event_type: []const u8,
        callback: EventCallback,
        user_ctx: ?*anyopaque,
        capture: bool,
    ) !void {
        return self.addEventListenerEx(node, event_type, callback, user_ctx, .{ .capture = capture });
    }

    pub fn addEventListenerEx(
        self: *EventRegistry,
        node: *Node,
        event_type: []const u8,
        callback: EventCallback,
        user_ctx: ?*anyopaque,
        opts: ListenerOptions,
    ) !void {
        // WHATWG DOM §2.6: if signal is already aborted, do not register
        if (opts.signal) |sig| {
            if (sig.aborted) return;
        }
        // Deduplicate identical (node, type, callback, capture) per WHATWG DOM §2.6
        for (self.listeners.items) |l| {
            if (l.node == node and l.callback == callback and l.capture == opts.capture and
                std.mem.eql(u8, l.event_type, event_type))
            {
                return;
            }
        }
        const dup_type = try self.allocator.dupe(u8, event_type);
        errdefer self.allocator.free(dup_type);
        const id = self.next_id;
        self.next_id += 1;
        try self.listeners.append(self.allocator, .{
            .id = id,
            .node = node,
            .event_type = dup_type,
            .callback = callback,
            .user_ctx = user_ctx,
            .capture = opts.capture,
            .once = opts.once,
            .passive = opts.passive,
            .signal = opts.signal,
        });
    }

    pub fn removeEventListener(
        self: *EventRegistry,
        node: *Node,
        event_type: []const u8,
        callback: EventCallback,
        capture: bool,
    ) bool {
        for (self.listeners.items, 0..) |l, i| {
            if (l.node == node and l.callback == callback and l.capture == capture and
                std.mem.eql(u8, l.event_type, event_type))
            {
                const removed = self.listeners.orderedRemove(i);
                self.allocator.free(removed.event_type);
                return true;
            }
        }
        return false;
    }

    fn removeById(self: *EventRegistry, id: u64) void {
        for (self.listeners.items, 0..) |l, i| {
            if (l.id == id) {
                const removed = self.listeners.orderedRemove(i);
                self.allocator.free(removed.event_type);
                return;
            }
        }
    }

    pub const ShadowHostFn = *const fn (ctx: ?*anyopaque, node: *Node) ?*Node;

    pub const PathEntry = struct {
        node: *Node,
        target: *Node,
    };

    /// Computes the WHATWG propagation path `[target, parent, ..., doc_root, (window)]`
    /// with Shadow DOM `composed` boundary handling and event retargeting.
    pub fn buildPath(
        self: *const EventRegistry,
        allocator: std.mem.Allocator,
        target: *Node,
        doc_root: ?*Node,
        window_target: ?*Node,
    ) ![]*Node {
        const entries = try self.buildComposedPath(allocator, target, doc_root, window_target, false, null, null);
        defer allocator.free(entries);
        const out = try allocator.alloc(*Node, entries.len);
        for (entries, 0..) |e, idx| out[idx] = e.node;
        return out;
    }

    pub fn buildComposedPath(
        self: *const EventRegistry,
        allocator: std.mem.Allocator,
        target: *Node,
        doc_root: ?*Node,
        window_target: ?*Node,
        composed: bool,
        shadow_fn: ?ShadowHostFn,
        shadow_ctx: ?*anyopaque,
    ) ![]PathEntry {
        var path: std.ArrayList(PathEntry) = .empty;
        errdefer path.deinit(allocator);

        if (window_target) |win| {
            if (target == win) {
                try path.append(allocator, .{ .node = win, .target = win });
                return path.toOwnedSlice(allocator);
            }
        }

        var cur: ?*Node = target;
        var cur_target: *Node = target;
        var hops: usize = 0;
        var reached_root = false;
        while (cur) |n| : (hops += 1) {
            if (hops > 512) break;
            try path.append(allocator, .{ .node = n, .target = cur_target });
            if (doc_root != null and n == doc_root.?) reached_root = true;
            const parent = ffi.zhtml_node_parent(n);
            if (parent) |p| {
                cur = p;
            } else if (composed) {
                if (shadow_fn) |sfn| {
                    if (sfn(shadow_ctx, n)) |host| {
                        // Cross shadow boundary and retarget event.target to host
                        cur_target = host;
                        cur = host;
                        continue;
                    }
                }
                cur = null;
            } else {
                cur = null;
            }
        }

        if (reached_root) {
            if (window_target) |win| {
                try path.append(allocator, .{ .node = win, .target = cur_target });
            }
        }
        _ = self;
        return path.toOwnedSlice(allocator);
    }

    pub fn dispatchEvent(self: *EventRegistry, target: *Node, event: *Event) !bool {
        return self.dispatchEventFull(target, event, null, null, null, null);
    }

    pub fn dispatchEventWithWindow(
        self: *EventRegistry,
        target: *Node,
        event: *Event,
        doc_root: ?*Node,
        window_target: ?*Node,
    ) !bool {
        return self.dispatchEventFull(target, event, doc_root, window_target, null, null);
    }

    /// Dispatch `event` on `target` following WHATWG DOM §2.9 (including Shadow DOM retargeting).
    pub fn dispatchEventFull(
        self: *EventRegistry,
        target: *Node,
        event: *Event,
        doc_root: ?*Node,
        window_target: ?*Node,
        shadow_fn: ?ShadowHostFn,
        shadow_ctx: ?*anyopaque,
    ) !bool {
        event.target = target;
        event.current_target = null;
        event.phase = @backingInt(EventPhase.none);
        event.default_prevented = false;
        event.propagation_stopped = false;
        event.immediate_stopped = false;
        event.in_passive_listener = false;

        const path = try self.buildComposedPath(
            self.allocator,
            target,
            doc_root,
            window_target,
            event.composed,
            shadow_fn,
            shadow_ctx,
        );
        defer self.allocator.free(path);

        const ev_type = event.typeSlice();

        // 1. CAPTURING_PHASE: outer -> parent (indices path.len-1 down to 1)
        if (path.len > 1) {
            event.phase = @backingInt(EventPhase.capturing);
            var i = path.len - 1;
            while (i >= 1) : (i -= 1) {
                if (event.propagation_stopped) break;
                event.target = path[i].target;
                try self.invokeListeners(path[i].node, ev_type, event, .capture_only);
                if (i == 1) break;
            }
        }

        // 2. AT_TARGET: index 0
        if (!event.propagation_stopped) {
            event.phase = @backingInt(EventPhase.at_target);
            event.target = path[0].target;
            try self.invokeListeners(target, ev_type, event, .all);
        }

        // 3. BUBBLING_PHASE: parent -> outer (indices 1 .. path.len-1)
        if (event.bubbles and !event.propagation_stopped and path.len > 1) {
            event.phase = @backingInt(EventPhase.bubbling);
            for (1..path.len) |i| {
                if (event.propagation_stopped) break;
                event.target = path[i].target;
                try self.invokeListeners(path[i].node, ev_type, event, .bubble_only);
            }
        }

        event.current_target = null;
        event.phase = @backingInt(EventPhase.none);
        event.in_passive_listener = false;
        return !event.default_prevented;
    }

    const InvokeFilter = enum { capture_only, bubble_only, all };

    fn invokeListeners(
        self: *EventRegistry,
        node: *Node,
        ev_type: []const u8,
        event: *Event,
        filter: InvokeFilter,
    ) !void {
        const SnapEntry = struct {
            id: u64,
            cb: EventCallback,
            ctx: ?*anyopaque,
            once: bool,
            passive: bool,
            signal: ?*const AbortSignal,
        };
        var snap: std.ArrayList(SnapEntry) = .empty;
        defer snap.deinit(self.allocator);

        var idx: usize = 0;
        while (idx < self.listeners.items.len) {
            const l = self.listeners.items[idx];
            if (l.signal) |sig| {
                if (sig.aborted) {
                    const removed = self.listeners.orderedRemove(idx);
                    self.allocator.free(removed.event_type);
                    continue;
                }
            }
            if (l.node == node and std.mem.eql(u8, l.event_type, ev_type)) {
                const match_phase = switch (filter) {
                    .capture_only => l.capture,
                    .bubble_only => !l.capture,
                    .all => true,
                };
                if (match_phase) {
                    try snap.append(self.allocator, .{
                        .id = l.id,
                        .cb = l.callback,
                        .ctx = l.user_ctx,
                        .once = l.once,
                        .passive = l.passive,
                        .signal = l.signal,
                    });
                }
            }
            idx += 1;
        }

        event.current_target = node;
        event.immediate_stopped = false;
        for (snap.items) |entry| {
            if (event.immediate_stopped) break;
            if (entry.signal) |sig| {
                if (sig.aborted) {
                    self.removeById(entry.id);
                    continue;
                }
            }
            // WHATWG DOM §2.9: remove `once` listener BEFORE invoking callback
            if (entry.once) self.removeById(entry.id);
            const prev_passive = event.in_passive_listener;
            event.in_passive_listener = entry.passive;
            entry.cb(event, entry.ctx);
            event.in_passive_listener = prev_passive;
        }
    }
};
