//! WHATWG Selectors API (`querySelector`, `querySelectorAll`, `matches`, `closest`)
//! powered by `libzcss` over `zhtml_get_dom_vtable()` (0 allocations per node).

const std = @import("std");
const ffi = @import("ffi.zig");

pub const Node = ffi.ZHtmlNode;

pub const Error = error{
    InvalidSelector,
    OutOfMemory,
};

const NODE_ELEMENT: c_int = 2;
const MAX_DEPTH: usize = 512;

pub fn matches(node: *const Node, selector_css: []const u8) Error!bool {
    return matchesWithVTable(node, selector_css, ffi.zhtml_get_dom_vtable(), null);
}

pub fn matchesWithVTable(node: *const Node, selector_css: []const u8, vt: *const ffi.ZHtmlDomVTable, ctx: ?*anyopaque) Error!bool {
    if (ffi.zhtml_node_get_kind(node) != NODE_ELEMENT) return false;
    const sel = ffi.zcss_selector_parse(if (selector_css.len == 0) null else selector_css.ptr, selector_css.len) orelse
        return error.InvalidSelector;
    defer ffi.zcss_selector_destroy(sel);

    return ffi.zcss_selector_matches(sel, vt, node, ctx) != 0;
}

pub fn closest(start_node: *Node, selector_css: []const u8) Error!?*Node {
    return closestWithVTable(start_node, selector_css, ffi.zhtml_get_dom_vtable(), null);
}

pub fn closestWithVTable(start_node: *Node, selector_css: []const u8, vt: *const ffi.ZHtmlDomVTable, ctx: ?*anyopaque) Error!?*Node {
    const sel = ffi.zcss_selector_parse(if (selector_css.len == 0) null else selector_css.ptr, selector_css.len) orelse
        return error.InvalidSelector;
    defer ffi.zcss_selector_destroy(sel);

    var cur: ?*Node = start_node;
    var hops: usize = 0;
    while (cur) |n| : (hops += 1) {
        if (hops > MAX_DEPTH) break;
        if (ffi.zhtml_node_get_kind(n) == NODE_ELEMENT) {
            if (ffi.zcss_selector_matches(sel, vt, n, ctx) != 0) return n;
        }
        cur = ffi.zhtml_node_parent(n);
    }
    return null;
}

pub fn querySelector(root: *Node, selector_css: []const u8) Error!?*Node {
    return querySelectorWithVTable(root, selector_css, ffi.zhtml_get_dom_vtable(), null);
}

pub fn querySelectorWithVTable(root: *Node, selector_css: []const u8, vt: *const ffi.ZHtmlDomVTable, ctx: ?*anyopaque) Error!?*Node {
    const sel = ffi.zcss_selector_parse(if (selector_css.len == 0) null else selector_css.ptr, selector_css.len) orelse
        return error.InvalidSelector;
    defer ffi.zcss_selector_destroy(sel);

    return findFirst(root, sel, vt, ctx, 0);
}

fn findFirst(parent: *Node, sel: *const ffi.ZCssSelector, vt: *const ffi.ZHtmlDomVTable, ctx: ?*anyopaque, depth: usize) ?*Node {
    if (depth > MAX_DEPTH) return null;
    var cur = ffi.zhtml_node_first_child(parent);
    while (cur) |ch| {
        if (ffi.zhtml_node_get_kind(ch) == NODE_ELEMENT) {
            if (ffi.zcss_selector_matches(sel, vt, ch, ctx) != 0) return ch;
        }
        if (findFirst(ch, sel, vt, ctx, depth + 1)) |found| return found;
        cur = ffi.zhtml_node_next_sibling(ch);
    }
    return null;
}

pub fn querySelectorAll(allocator: std.mem.Allocator, root: *Node, selector_css: []const u8) Error![]*Node {
    return querySelectorAllWithVTable(allocator, root, selector_css, ffi.zhtml_get_dom_vtable(), null);
}

pub fn querySelectorAllWithVTable(allocator: std.mem.Allocator, root: *Node, selector_css: []const u8, vt: *const ffi.ZHtmlDomVTable, ctx: ?*anyopaque) Error![]*Node {
    const sel = ffi.zcss_selector_parse(if (selector_css.len == 0) null else selector_css.ptr, selector_css.len) orelse
        return error.InvalidSelector;
    defer ffi.zcss_selector_destroy(sel);

    var out: std.ArrayList(*Node) = .empty;
    errdefer out.deinit(allocator);
    try collectAll(allocator, root, sel, vt, ctx, &out, 0);
    return out.toOwnedSlice(allocator) catch return error.OutOfMemory;
}

fn collectAll(
    allocator: std.mem.Allocator,
    parent: *Node,
    sel: *const ffi.ZCssSelector,
    vt: *const ffi.ZHtmlDomVTable,
    ctx: ?*anyopaque,
    out: *std.ArrayList(*Node),
    depth: usize,
) Error!void {
    if (depth > MAX_DEPTH) return;
    var cur = ffi.zhtml_node_first_child(parent);
    while (cur) |ch| {
        if (ffi.zhtml_node_get_kind(ch) == NODE_ELEMENT) {
            if (ffi.zcss_selector_matches(sel, vt, ch, ctx) != 0) {
                out.append(allocator, ch) catch return error.OutOfMemory;
            }
        }
        try collectAll(allocator, ch, sel, vt, ctx, out, depth + 1);
        cur = ffi.zhtml_node_next_sibling(ch);
    }
}

pub fn getElementsByTagName(allocator: std.mem.Allocator, root: *Node, tag: []const u8) Error![]*Node {
    var out: std.ArrayList(*Node) = .empty;
    errdefer out.deinit(allocator);
    try collectByTag(allocator, root, tag, &out, 0);
    return out.toOwnedSlice(allocator) catch return error.OutOfMemory;
}

fn collectByTag(allocator: std.mem.Allocator, parent: *Node, tag: []const u8, out: *std.ArrayList(*Node), depth: usize) Error!void {
    if (depth > MAX_DEPTH) return;
    var cur = ffi.zhtml_node_first_child(parent);
    while (cur) |ch| {
        if (ffi.zhtml_node_get_kind(ch) == NODE_ELEMENT) {
            const name = ffi.zhtml_node_tag_name(ch).toSlice();
            if (std.mem.eql(u8, tag, "*") or std.ascii.eqlIgnoreCase(name, tag)) {
                out.append(allocator, ch) catch return error.OutOfMemory;
            }
        }
        try collectByTag(allocator, ch, tag, out, depth + 1);
        cur = ffi.zhtml_node_next_sibling(ch);
    }
}

pub fn getElementsByClassName(allocator: std.mem.Allocator, root: *Node, cls: []const u8) Error![]*Node {
    var out: std.ArrayList(*Node) = .empty;
    errdefer out.deinit(allocator);
    try collectByClass(allocator, root, cls, &out, 0);
    return out.toOwnedSlice(allocator) catch return error.OutOfMemory;
}

fn collectByClass(allocator: std.mem.Allocator, parent: *Node, cls: []const u8, out: *std.ArrayList(*Node), depth: usize) Error!void {
    if (depth > MAX_DEPTH) return;
    var cur = ffi.zhtml_node_first_child(parent);
    while (cur) |ch| {
        if (ffi.zhtml_node_get_kind(ch) == NODE_ELEMENT) {
            if (ffi.zhtml_node_has_class(ch, if (cls.len == 0) null else cls.ptr, cls.len) != 0) {
                out.append(allocator, ch) catch return error.OutOfMemory;
            }
        }
        try collectByClass(allocator, ch, cls, out, depth + 1);
        cur = ffi.zhtml_node_next_sibling(ch);
    }
}
