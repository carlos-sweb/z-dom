//! Dynamic interactive element state (`:hover`, `:focus`, `:active`, `:checked`,
//! `:disabled`, `:focus-within`, `:target`, etc.), form value state, and the
//! enriched `zcss_dom_vtable` connecting live DOM state directly to `libzcss`
//! with zero changes to `z-css` or `z-html`.

const std = @import("std");
const ffi = @import("ffi.zig");

pub const Node = ffi.ZHtmlNode;

pub const StateFlag = struct {
    pub const HOVER: u16 = 1 << 0;
    pub const FOCUS: u16 = 1 << 1;
    pub const ACTIVE: u16 = 1 << 2;
    pub const CHECKED: u16 = 1 << 3;
    pub const DISABLED: u16 = 1 << 4;
    pub const VISITED: u16 = 1 << 5;
    pub const LINK: u16 = 1 << 6;
    pub const TARGET: u16 = 1 << 7;
    pub const FOCUS_WITHIN: u16 = 1 << 8;
    pub const READ_ONLY: u16 = 1 << 9;
    pub const REQUIRED: u16 = 1 << 10;
    pub const VALID: u16 = 1 << 11;
    pub const INVALID: u16 = 1 << 12;
};

/// Exact C-ABI layout matching `zcss_dom_vtable` in `z_css.h`.
pub const DomVTable = extern struct {
    tag_name: *const fn (?*anyopaque, *const anyopaque) callconv(.c) ffi.CStr,
    namespace_uri: *const fn (?*anyopaque, *const anyopaque) callconv(.c) ffi.CStr,
    id: *const fn (?*anyopaque, *const anyopaque) callconv(.c) ffi.CStr,
    has_class: *const fn (?*anyopaque, *const anyopaque, [*]const u8, usize) callconv(.c) c_int,
    get_attribute: *const fn (?*anyopaque, *const anyopaque, [*]const u8, usize) callconv(.c) ffi.CStr,
    parent_element: *const fn (?*anyopaque, *const anyopaque) callconv(.c) ?*const anyopaque,
    prev_element_sibling: *const fn (?*anyopaque, *const anyopaque) callconv(.c) ?*const anyopaque,
    next_element_sibling: *const fn (?*anyopaque, *const anyopaque) callconv(.c) ?*const anyopaque,
    first_element_child: *const fn (?*anyopaque, *const anyopaque) callconv(.c) ?*const anyopaque,
    is_empty: *const fn (?*anyopaque, *const anyopaque) callconv(.c) c_int,
    matches_pseudo_class: *const fn (?*anyopaque, *const anyopaque, [*]const u8, usize) callconv(.c) c_int,
};

pub const StateManager = struct {
    allocator: std.mem.Allocator,
    flags: std.AutoHashMap(usize, u16),
    form_values: std.AutoHashMap(usize, []u8),
    checked_override: std.AutoHashMap(usize, bool),
    active_element: ?*Node = null,
    vtable: DomVTable,

    pub fn init(allocator: std.mem.Allocator) StateManager {
        const base: *const DomVTable = @ptrCast(@alignCast(ffi.zhtml_get_dom_vtable()));
        var vt = base.*;
        vt.matches_pseudo_class = matchesPseudoClass;
        return .{
            .allocator = allocator,
            .flags = std.AutoHashMap(usize, u16).init(allocator),
            .form_values = std.AutoHashMap(usize, []u8).init(allocator),
            .checked_override = std.AutoHashMap(usize, bool).init(allocator),
            .vtable = vt,
        };
    }

    pub fn deinit(self: *StateManager) void {
        var it = self.form_values.valueIterator();
        while (it.next()) |v| self.allocator.free(v.*);
        self.form_values.deinit();
        self.checked_override.deinit();
        self.flags.deinit();
        self.* = undefined;
    }

    pub inline fn domVTable(self: *const StateManager) *const ffi.ZHtmlDomVTable {
        return @ptrCast(&self.vtable);
    }

    pub fn setState(self: *StateManager, node: *const Node, mask: u16, enabled: bool) !void {
        const key = @intFromPtr(node);
        const cur = self.flags.get(key) orelse 0;
        const next = if (enabled) (cur | mask) else (cur & ~mask);
        if (next == 0) {
            _ = self.flags.remove(key);
        } else {
            try self.flags.put(key, next);
        }
        if ((mask & StateFlag.CHECKED) != 0) {
            try self.checked_override.put(key, enabled);
        }
    }

    pub fn hasState(self: *const StateManager, node: *const Node, mask: u16) bool {
        const cur = self.flags.get(@intFromPtr(node)) orelse 0;
        return (cur & mask) == mask;
    }

    /// Sets `document.activeElement`, updating `:focus` and ancestor `:focus-within`.
    pub fn setFocus(self: *StateManager, node_opt: ?*Node) !void {
        if (self.active_element) |old| {
            try self.setState(old, StateFlag.FOCUS, false);
            var cur: ?*const Node = old;
            while (cur) |n| {
                try self.setState(n, StateFlag.FOCUS_WITHIN, false);
                cur = ffi.zhtml_node_parent(n);
            }
        }
        self.active_element = node_opt;
        if (node_opt) |n| {
            try self.setState(n, StateFlag.FOCUS, true);
            var cur: ?*const Node = n;
            while (cur) |anc| {
                try self.setState(anc, StateFlag.FOCUS_WITHIN, true);
                cur = ffi.zhtml_node_parent(anc);
            }
        }
    }

    // --- Form control dirty values & reset ---
    pub fn setFormValue(self: *StateManager, node: *const Node, value: []const u8) !void {
        const key = @intFromPtr(node);
        const copy = try self.allocator.dupe(u8, value);
        if (self.form_values.fetchPut(key, copy) catch |err| {
            self.allocator.free(copy);
            return err;
        }) |prev| {
            self.allocator.free(prev.value);
        }
    }

    pub fn getFormValue(self: *const StateManager, node: *const Node) []const u8 {
        if (self.form_values.get(@intFromPtr(node))) |v| return v;
        return ffi.zhtml_node_get_attribute(node, "value", 5).toSlice();
    }

    pub fn isChecked(self: *const StateManager, node: *const Node) bool {
        if (self.checked_override.get(@intFromPtr(node))) |b| return b;
        if (self.hasState(node, StateFlag.CHECKED)) return true;
        return hasHtmlAttr(node, "checked");
    }

    pub fn isDisabled(self: *const StateManager, node: *const Node) bool {
        if (self.hasState(node, StateFlag.DISABLED)) return true;
        return hasHtmlAttr(node, "disabled");
    }

    pub fn resetForm(self: *StateManager, form_node: *const Node) void {
        var cur = ffi.zhtml_node_first_child(form_node);
        while (cur) |ch| {
            const key = @intFromPtr(ch);
            if (self.form_values.fetchRemove(key)) |kv| {
                self.allocator.free(kv.value);
            }
            _ = self.checked_override.remove(key);
            if (self.flags.getPtr(key)) |fp| {
                fp.* &= ~StateFlag.CHECKED;
            }
            self.resetForm(ch);
            cur = ffi.zhtml_node_next_sibling(ch);
        }
    }
};

fn hasHtmlAttr(node: *const Node, name: []const u8) bool {
    if (ffi.zhtml_node_attr_count(node) == 0) return false;
    const s = ffi.zhtml_node_get_attribute(node, name.ptr, name.len);
    if (s.len > 0) return true;
    // Boolean attribute (`<input disabled>`): `libzhtml` returns a distinct arena pointer
    // when present vs its internal static empty-string sentinel when missing.
    const probe = ffi.zhtml_node_get_attribute(node, "__zdom_probe_missing__", 22);
    return s.ptr != probe.ptr;
}

fn isFormControl(node: *const Node) bool {
    const tag = ffi.zhtml_node_tag_name(node).toSlice();
    return std.ascii.eqlIgnoreCase(tag, "input") or
        std.ascii.eqlIgnoreCase(tag, "button") or
        std.ascii.eqlIgnoreCase(tag, "select") or
        std.ascii.eqlIgnoreCase(tag, "textarea") or
        std.ascii.eqlIgnoreCase(tag, "option") or
        std.ascii.eqlIgnoreCase(tag, "fieldset");
}

fn matchesPseudoClass(ctx: ?*anyopaque, node_ptr: *const anyopaque, name_ptr: [*]const u8, name_len: usize) callconv(.c) c_int {
    const sm: *const StateManager = if (ctx) |c| @ptrCast(@alignCast(c)) else return 0;
    const node: *const Node = @ptrCast(@alignCast(node_ptr));
    const name = name_ptr[0..name_len];

    if (std.ascii.eqlIgnoreCase(name, "hover")) return if (sm.hasState(node, StateFlag.HOVER)) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "focus")) return if (sm.hasState(node, StateFlag.FOCUS)) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "focus-within")) return if (sm.hasState(node, StateFlag.FOCUS_WITHIN)) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "active")) return if (sm.hasState(node, StateFlag.ACTIVE)) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "checked")) return if (sm.isChecked(node)) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "disabled")) return if (sm.isDisabled(node)) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "enabled")) return if (isFormControl(node) and !sm.isDisabled(node)) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "visited")) return if (sm.hasState(node, StateFlag.VISITED)) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "target")) return if (sm.hasState(node, StateFlag.TARGET)) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "required")) return if (sm.hasState(node, StateFlag.REQUIRED) or hasHtmlAttr(node, "required")) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "optional")) return if (isFormControl(node) and !sm.hasState(node, StateFlag.REQUIRED) and !hasHtmlAttr(node, "required")) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "read-only")) return if (sm.hasState(node, StateFlag.READ_ONLY) or hasHtmlAttr(node, "readonly")) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "read-write")) return if (!sm.hasState(node, StateFlag.READ_ONLY) and !hasHtmlAttr(node, "readonly")) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "valid")) return if (sm.hasState(node, StateFlag.VALID)) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "invalid")) return if (sm.hasState(node, StateFlag.INVALID)) 1 else 0;
    if (std.ascii.eqlIgnoreCase(name, "link") or std.ascii.eqlIgnoreCase(name, "any-link")) {
        if (sm.hasState(node, StateFlag.LINK)) return 1;
        const tag = ffi.zhtml_node_tag_name(node).toSlice();
        if ((std.ascii.eqlIgnoreCase(tag, "a") or std.ascii.eqlIgnoreCase(tag, "area")) and
            ffi.zhtml_node_get_attribute(node, "href", 4).len > 0)
        {
            return 1;
        }
        return 0;
    }
    return 0;
}
