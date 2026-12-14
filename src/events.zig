//! WHATWG DOM §2.9 `EventTarget` implementation:
//! Capture -> At-Target -> Bubble propagation, `stopPropagation`,
//! `stopImmediatePropagation`, and `preventDefault`.

const std = @import("std");
const ffi = @import("ffi.zig");

pub const Node = ffi.ZHtmlNode;

pub const EventPhase = enum(u8) {
    none = 0,
    capturing = 1,
    at_target = 2,
    bubbling = 3,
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
        if (self.cancelable) self.default_prevented = true;
    }
};

pub const EventCallback = *const fn (event: *Event, user_ctx: ?*anyopaque) callconv(.c) void;

const Listener = struct {
    node: *Node,
    event_type: []u8,
    callback: EventCallback,
    user_ctx: ?*anyopaque,
    capture: bool,
};

pub const EventRegistry = struct {
    allocator: std.mem.Allocator,
    listeners: std.ArrayList(Listener) = .empty,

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
        // Deduplicate identical (node, type, callback, capture) per WHATWG DOM §2.6
        for (self.listeners.items) |l| {
            if (l.node == node and l.callback == callback and l.capture == capture and
                std.mem.eql(u8, l.event_type, event_type))
            {
                return;
            }
        }
        const dup_type = try self.allocator.dupe(u8, event_type);
        errdefer self.allocator.free(dup_type);
        try self.listeners.append(self.allocator, .{
            .node = node,
            .event_type = dup_type,
            .callback = callback,
            .user_ctx = user_ctx,
            .capture = capture,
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

    /// Dispatch `event` on `target` following WHATWG DOM §2.9:
    /// 1. CAPTURING_PHASE (root -> parent, capture=true)
    /// 2. AT_TARGET (target, all listeners in registration order)
    /// 3. BUBBLING_PHASE (parent -> root if bubbles, capture=false)
    /// Returns `true` if the event was NOT canceled (`!default_prevented`).
    pub fn dispatchEvent(self: *EventRegistry, target: *Node, event: *Event) !bool {
        event.target = target;
        event.current_target = null;
        event.phase = @backingInt(EventPhase.none);
        event.default_prevented = false;
        event.propagation_stopped = false;
        event.immediate_stopped = false;

        // Build ancestor path: [target, parent, ..., root]
        var path: std.ArrayList(*Node) = .empty;
        defer path.deinit(self.allocator);

        var cur: ?*Node = target;
        var hops: usize = 0;
        while (cur) |n| : (hops += 1) {
            if (hops > 512) break;
            try path.append(self.allocator, n);
            cur = ffi.zhtml_node_parent(n);
        }

        const ev_type = event.typeSlice();

        // 1. CAPTURING_PHASE: root -> parent (indices path.len-1 down to 1)
        if (path.items.len > 1) {
            event.phase = @backingInt(EventPhase.capturing);
            var i = path.items.len - 1;
            while (i >= 1) : (i -= 1) {
                if (event.propagation_stopped) break;
                try self.invokeListeners(path.items[i], ev_type, event, .capture_only);
                if (i == 1) break;
            }
        }

        // 2. AT_TARGET: index 0
        if (!event.propagation_stopped) {
            event.phase = @backingInt(EventPhase.at_target);
            try self.invokeListeners(target, ev_type, event, .all);
        }

        // 3. BUBBLING_PHASE: parent -> root (indices 1 .. path.len-1)
        if (event.bubbles and !event.propagation_stopped and path.items.len > 1) {
            event.phase = @backingInt(EventPhase.bubbling);
            for (1..path.items.len) |i| {
                if (event.propagation_stopped) break;
                try self.invokeListeners(path.items[i], ev_type, event, .bubble_only);
            }
        }

        event.current_target = null;
        event.phase = @backingInt(EventPhase.none);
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
        // Snapshot matching listeners so callbacks may safely mutate listener lists
        var snap: std.ArrayList(struct { cb: EventCallback, ctx: ?*anyopaque }) = .empty;
        defer snap.deinit(self.allocator);

        for (self.listeners.items) |l| {
            if (l.node != node) continue;
            if (!std.mem.eql(u8, l.event_type, ev_type)) continue;
            const match_phase = switch (filter) {
                .capture_only => l.capture,
                .bubble_only => !l.capture,
                .all => true,
            };
            if (match_phase) {
                try snap.append(self.allocator, .{ .cb = l.callback, .ctx = l.user_ctx });
            }
        }

        event.current_target = node;
        event.immediate_stopped = false;
        for (snap.items) |entry| {
            if (event.immediate_stopped) break;
            entry.cb(event, entry.ctx);
        }
    }
};
