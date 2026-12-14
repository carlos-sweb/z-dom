//! WHATWG DOM §4.3 `MutationObserver` implementation.
//! Zero-overhead fast path when no observers are active (`hasActive() == false`).

const std = @import("std");
const ffi = @import("ffi.zig");

pub const Node = ffi.ZHtmlNode;

pub const MutationKind = enum(u8) {
    child_list = 0,
    attributes = 1,
    character_data = 2,
};

pub const MutationObserverInit = struct {
    child_list: bool = false,
    attributes: bool = false,
    character_data: bool = false,
    subtree: bool = false,
    attribute_old_value: bool = false,
    character_data_old_value: bool = false,
    attribute_filter: []const []const u8 = &.{},
};

pub const MutationRecord = struct {
    kind: MutationKind,
    target: *Node,
    added_nodes: []*Node = &.{},
    removed_nodes: []*Node = &.{},
    previous_sibling: ?*Node = null,
    next_sibling: ?*Node = null,
    attribute_name: ?[]u8 = null,
    old_value: ?[]u8 = null,

    pub fn deinit(self: *MutationRecord, allocator: std.mem.Allocator) void {
        if (self.added_nodes.len > 0) allocator.free(self.added_nodes);
        if (self.removed_nodes.len > 0) allocator.free(self.removed_nodes);
        if (self.attribute_name) |a| allocator.free(a);
        if (self.old_value) |v| allocator.free(v);
        self.* = undefined;
    }
};

pub const MutationCallback = *const fn (obs_id: u32, record_count: usize, user_ctx: ?*anyopaque) callconv(.c) void;

const Registration = struct {
    target: *Node,
    child_list: bool,
    attributes: bool,
    character_data: bool,
    subtree: bool,
    attribute_old_value: bool,
    character_data_old_value: bool,
    attribute_filter: [][]u8,

    fn deinit(self: *Registration, allocator: std.mem.Allocator) void {
        for (self.attribute_filter) |f| allocator.free(f);
        if (self.attribute_filter.len > 0) allocator.free(self.attribute_filter);
    }

    fn matchesAttrFilter(self: *const Registration, name: []const u8) bool {
        if (self.attribute_filter.len == 0) return true;
        for (self.attribute_filter) |f| {
            if (std.mem.eql(u8, f, name)) return true;
        }
        return false;
    }
};

const ObserverEntry = struct {
    id: u32,
    callback: ?MutationCallback,
    user_ctx: ?*anyopaque,
    regs: std.ArrayList(Registration) = .empty,
    queue: std.ArrayList(MutationRecord) = .empty,

    fn deinit(self: *ObserverEntry, allocator: std.mem.Allocator) void {
        for (self.regs.items) |*r| r.deinit(allocator);
        self.regs.deinit(allocator);
        for (self.queue.items) |*rec| rec.deinit(allocator);
        self.queue.deinit(allocator);
    }
};

pub const MutationRegistry = struct {
    allocator: std.mem.Allocator,
    observers: std.ArrayList(ObserverEntry) = .empty,
    next_id: u32 = 1,
    active_regs: usize = 0,

    pub fn init(allocator: std.mem.Allocator) MutationRegistry {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *MutationRegistry) void {
        for (self.observers.items) |*obs| obs.deinit(self.allocator);
        self.observers.deinit(self.allocator);
        self.* = undefined;
    }

    pub inline fn hasActive(self: *const MutationRegistry) bool {
        return self.active_regs > 0;
    }

    pub fn createObserver(self: *MutationRegistry, callback: ?MutationCallback, user_ctx: ?*anyopaque) !u32 {
        const id = self.next_id;
        self.next_id += 1;
        try self.observers.append(self.allocator, .{
            .id = id,
            .callback = callback,
            .user_ctx = user_ctx,
        });
        return id;
    }

    fn findObserver(self: *MutationRegistry, obs_id: u32) ?*ObserverEntry {
        for (self.observers.items) |*obs| {
            if (obs.id == obs_id) return obs;
        }
        return null;
    }

    pub fn observe(self: *MutationRegistry, obs_id: u32, target: *Node, init_opts: MutationObserverInit) !void {
        const obs = self.findObserver(obs_id) orelse return error.NotFound;
        var opts = init_opts;
        // Per WHATWG DOM §4.3.2: attributeOldValue/attributeFilter imply attributes=true; characterDataOldValue implies characterData=true
        if (opts.attribute_old_value or opts.attribute_filter.len > 0) opts.attributes = true;
        if (opts.character_data_old_value) opts.character_data = true;
        if (!opts.child_list and !opts.attributes and !opts.character_data) return error.InvalidOptions;

        var filter_copy: [][]u8 = &.{};
        if (opts.attribute_filter.len > 0) {
            filter_copy = try self.allocator.alloc([]u8, opts.attribute_filter.len);
            var built: usize = 0;
            errdefer {
                for (filter_copy[0..built]) |f| self.allocator.free(f);
                self.allocator.free(filter_copy);
            }
            for (opts.attribute_filter, 0..) |f, idx| {
                filter_copy[idx] = try self.allocator.dupe(u8, f);
                built += 1;
            }
        }

        const new_reg = Registration{
            .target = target,
            .child_list = opts.child_list,
            .attributes = opts.attributes,
            .character_data = opts.character_data,
            .subtree = opts.subtree,
            .attribute_old_value = opts.attribute_old_value,
            .character_data_old_value = opts.character_data_old_value,
            .attribute_filter = filter_copy,
        };

        // Replace existing registration on same target if present
        for (obs.regs.items) |*r| {
            if (r.target == target) {
                r.deinit(self.allocator);
                r.* = new_reg;
                return;
            }
        }
        try obs.regs.append(self.allocator, new_reg);
        self.active_regs += 1;
    }

    pub fn disconnect(self: *MutationRegistry, obs_id: u32) void {
        const obs = self.findObserver(obs_id) orelse return;
        self.active_regs -= obs.regs.items.len;
        for (obs.regs.items) |*r| r.deinit(self.allocator);
        obs.regs.clearRetainingCapacity();
        for (obs.queue.items) |*rec| rec.deinit(self.allocator);
        obs.queue.clearRetainingCapacity();
    }

    pub fn destroyObserver(self: *MutationRegistry, obs_id: u32) void {
        for (self.observers.items, 0..) |*obs, i| {
            if (obs.id == obs_id) {
                self.active_regs -= obs.regs.items.len;
                obs.deinit(self.allocator);
                _ = self.observers.orderedRemove(i);
                return;
            }
        }
    }

    pub fn pendingCount(self: *MutationRegistry, obs_id: u32) usize {
        const obs = self.findObserver(obs_id) orelse return 0;
        return obs.queue.items.len;
    }

    pub fn takeRecords(self: *MutationRegistry, obs_id: u32, allocator: std.mem.Allocator) ![]MutationRecord {
        const obs = self.findObserver(obs_id) orelse return &.{};
        if (obs.queue.items.len == 0) return &.{};
        const out = try allocator.alloc(MutationRecord, obs.queue.items.len);
        @memcpy(out, obs.queue.items);
        obs.queue.clearRetainingCapacity();
        return out;
    }

    pub fn freeRecords(allocator: std.mem.Allocator, records: []MutationRecord) void {
        for (records) |*rec| rec.deinit(allocator);
        if (records.len > 0) allocator.free(records);
    }

    /// Invokes callbacks for all observers with queued records, clearing their queues afterward.
    pub fn flush(self: *MutationRegistry) void {
        for (self.observers.items) |*obs| {
            if (obs.queue.items.len == 0) continue;
            const count = obs.queue.items.len;
            if (obs.callback) |cb| {
                cb(obs.id, count, obs.user_ctx);
            }
            for (obs.queue.items) |*rec| rec.deinit(self.allocator);
            obs.queue.clearRetainingCapacity();
        }
    }

    // --- Mutation recording hooks ---
    pub fn recordChildList(
        self: *MutationRegistry,
        target: *Node,
        added: []const *Node,
        removed: []const *Node,
        prev_sib: ?*Node,
        next_sib: ?*Node,
    ) void {
        if (!self.hasActive()) return;
        for (self.observers.items) |*obs| {
            if (!matchesChain(obs.regs.items, target, .child_list, null)) continue;
            const added_copy: []*Node = if (added.len > 0) (self.allocator.dupe(*Node, added) catch continue) else &.{};
            const removed_copy: []*Node = if (removed.len > 0) (self.allocator.dupe(*Node, removed) catch {
                if (added_copy.len > 0) self.allocator.free(added_copy);
                continue;
            }) else &.{};
            obs.queue.append(self.allocator, .{
                .kind = .child_list,
                .target = target,
                .added_nodes = added_copy,
                .removed_nodes = removed_copy,
                .previous_sibling = prev_sib,
                .next_sibling = next_sib,
            }) catch {
                if (added_copy.len > 0) self.allocator.free(added_copy);
                if (removed_copy.len > 0) self.allocator.free(removed_copy);
            };
        }
    }

    pub fn recordAttribute(self: *MutationRegistry, target: *Node, attr_name: []const u8, old_val: ?[]const u8) void {
        if (!self.hasActive()) return;
        for (self.observers.items) |*obs| {
            var want_old = false;
            if (!matchesChainAttr(obs.regs.items, target, attr_name, &want_old)) continue;
            const name_copy = self.allocator.dupe(u8, attr_name) catch continue;
            const old_copy: ?[]u8 = if (want_old)
                (if (old_val) |ov| (self.allocator.dupe(u8, ov) catch null) else null)
            else
                null;
            obs.queue.append(self.allocator, .{
                .kind = .attributes,
                .target = target,
                .attribute_name = name_copy,
                .old_value = old_copy,
            }) catch {
                self.allocator.free(name_copy);
                if (old_copy) |oc| self.allocator.free(oc);
            };
        }
    }

    pub fn recordCharacterData(self: *MutationRegistry, target: *Node, old_val: []const u8) void {
        if (!self.hasActive()) return;
        for (self.observers.items) |*obs| {
            var want_old = false;
            if (!matchesChainCharData(obs.regs.items, target, &want_old)) continue;
            const old_copy: ?[]u8 = if (want_old) (self.allocator.dupe(u8, old_val) catch null) else null;
            obs.queue.append(self.allocator, .{
                .kind = .character_data,
                .target = target,
                .old_value = old_copy,
            }) catch {
                if (old_copy) |oc| self.allocator.free(oc);
            };
        }
    }

    fn matchesChain(regs: []const Registration, target: *Node, kind: MutationKind, _: ?[]const u8) bool {
        var cur: ?*Node = target;
        var is_self = true;
        while (cur) |n| {
            for (regs) |r| {
                if (r.target != n) continue;
                if (!is_self and !r.subtree) continue;
                if (kind == .child_list and r.child_list) return true;
            }
            is_self = false;
            cur = ffi.zhtml_node_parent(n);
        }
        return false;
    }

    fn matchesChainAttr(regs: []const Registration, target: *Node, attr_name: []const u8, want_old: *bool) bool {
        var matched = false;
        var cur: ?*Node = target;
        var is_self = true;
        while (cur) |n| {
            for (regs) |r| {
                if (r.target != n) continue;
                if (!is_self and !r.subtree) continue;
                if (r.attributes and r.matchesAttrFilter(attr_name)) {
                    matched = true;
                    if (r.attribute_old_value) want_old.* = true;
                }
            }
            is_self = false;
            cur = ffi.zhtml_node_parent(n);
        }
        return matched;
    }

    fn matchesChainCharData(regs: []const Registration, target: *Node, want_old: *bool) bool {
        var matched = false;
        var cur: ?*Node = target;
        var is_self = true;
        while (cur) |n| {
            for (regs) |r| {
                if (r.target != n) continue;
                if (!is_self and !r.subtree) continue;
                if (r.character_data) {
                    matched = true;
                    if (r.character_data_old_value) want_old.* = true;
                }
            }
            is_self = false;
            cur = ffi.zhtml_node_parent(n);
        }
        return matched;
    }
};
