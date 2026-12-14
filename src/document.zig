//! Unified WHATWG `Document` combining `libzhtml`, `libzcss`, `classList`,
//! DOM mutation, Selectors API, `getComputedStyle`, and `EventTarget`.

const std = @import("std");
const ffi = @import("ffi.zig");
const selectors = @import("selectors.zig");
const style_mod = @import("style.zig");
const events_mod = @import("events.zig");

pub const Node = ffi.ZHtmlNode;
pub const MediaEnv = style_mod.MediaEnv;
pub const ComputedStyle = style_mod.ComputedStyle;
pub const Event = events_mod.Event;
pub const EventCallback = events_mod.EventCallback;

pub const Namespace = enum(c_int) {
    html = 0,
    svg = 1,
    mathml = 2,
};

pub const Document = struct {
    allocator: std.mem.Allocator,
    raw: *ffi.ZHtmlDocument,
    styles: style_mod.StyleSheetManager,
    events: events_mod.EventRegistry,

    pub fn parse(allocator: std.mem.Allocator, html: []const u8) !Document {
        const ptr: ?[*]const u8 = if (html.len == 0) null else html.ptr;
        const raw = ffi.zhtml_parse_document(ptr, html.len) orelse return error.OutOfMemory;
        return .{
            .allocator = allocator,
            .raw = raw,
            .styles = style_mod.StyleSheetManager.init(allocator),
            .events = events_mod.EventRegistry.init(allocator),
        };
    }

    pub fn parseFragment(allocator: std.mem.Allocator, html: []const u8, context_tag: []const u8) !Document {
        const ptr: ?[*]const u8 = if (html.len == 0) null else html.ptr;
        const ctx_ptr: ?[*]const u8 = if (context_tag.len == 0) null else context_tag.ptr;
        const raw = ffi.zhtml_parse_fragment(ptr, html.len, ctx_ptr, context_tag.len) orelse return error.OutOfMemory;
        return .{
            .allocator = allocator,
            .raw = raw,
            .styles = style_mod.StyleSheetManager.init(allocator),
            .events = events_mod.EventRegistry.init(allocator),
        };
    }

    pub fn deinit(self: *Document) void {
        self.events.deinit();
        self.styles.deinit();
        ffi.zhtml_document_destroy(self.raw);
        self.* = undefined;
    }

    // --- Core document roots ---
    pub fn root(self: *const Document) *Node {
        return ffi.zhtml_document_root(self.raw).?;
    }

    pub fn htmlElement(self: *const Document) ?*Node {
        return ffi.zhtml_document_html(self.raw);
    }

    pub fn head(self: *const Document) ?*Node {
        return ffi.zhtml_document_head(self.raw);
    }

    pub fn body(self: *const Document) ?*Node {
        return ffi.zhtml_document_body(self.raw);
    }

    pub fn getElementById(self: *const Document, id: []const u8) ?*Node {
        if (id.len == 0) return null;
        return ffi.zhtml_document_get_element_by_id(self.raw, id.ptr, id.len);
    }

    // --- Selectors API ---
    pub fn querySelector(self: *const Document, selector_css: []const u8) selectors.Error!?*Node {
        return selectors.querySelector(self.root(), selector_css);
    }

    pub fn querySelectorAll(self: *const Document, allocator: std.mem.Allocator, selector_css: []const u8) selectors.Error![]*Node {
        return selectors.querySelectorAll(allocator, self.root(), selector_css);
    }

    pub fn querySelectorFrom(root_node: *Node, selector_css: []const u8) selectors.Error!?*Node {
        return selectors.querySelector(root_node, selector_css);
    }

    pub fn querySelectorAllFrom(allocator: std.mem.Allocator, root_node: *Node, selector_css: []const u8) selectors.Error![]*Node {
        return selectors.querySelectorAll(allocator, root_node, selector_css);
    }

    pub fn matches(node: *const Node, selector_css: []const u8) selectors.Error!bool {
        return selectors.matches(node, selector_css);
    }

    pub fn closest(node: *Node, selector_css: []const u8) selectors.Error!?*Node {
        return selectors.closest(node, selector_css);
    }

    // --- Stylesheets & Computed Style ---
    pub fn addStylesheet(self: *Document, css: []const u8) !void {
        try self.styles.addStylesheet(css);
    }

    pub fn getComputedStyle(self: *Document, node: *const Node, env: MediaEnv) !ComputedStyle {
        return self.styles.computeStyle(self.root(), node, env);
    }

    // --- Node creation & mutation ---
    pub fn createElement(self: *Document, tag: []const u8) !*Node {
        return self.createElementNS(tag, .html);
    }

    pub fn createElementNS(self: *Document, tag: []const u8, ns: Namespace) !*Node {
        return ffi.zhtml_document_create_element(self.raw, tag.ptr, tag.len, @backingInt(ns)) orelse error.OutOfMemory;
    }

    pub fn createTextNode(self: *Document, text: []const u8) !*Node {
        const ptr: ?[*]const u8 = if (text.len == 0) null else text.ptr;
        return ffi.zhtml_document_create_text(self.raw, ptr, text.len) orelse error.OutOfMemory;
    }

    pub fn createComment(self: *Document, text: []const u8) !*Node {
        const ptr: ?[*]const u8 = if (text.len == 0) null else text.ptr;
        return ffi.zhtml_document_create_comment(self.raw, ptr, text.len) orelse error.OutOfMemory;
    }

    pub fn cloneNode(self: *Document, node: *const Node, deep: bool) !*Node {
        return ffi.zhtml_document_clone_node(self.raw, node, if (deep) 1 else 0) orelse error.OutOfMemory;
    }

    pub fn appendChild(self: *Document, parent: *Node, child: *Node) void {
        _ = ffi.zhtml_node_append_child(parent, child);
        self.styles.invalidate();
    }

    pub fn insertBefore(self: *Document, parent: *Node, child: *Node, ref: ?*Node) void {
        _ = ffi.zhtml_node_insert_before(parent, child, ref);
        self.styles.invalidate();
    }

    pub fn removeChild(self: *Document, parent: *Node, child: *Node) void {
        _ = ffi.zhtml_node_remove_child(parent, child);
        self.styles.invalidate();
    }

    pub fn setAttribute(self: *Document, node: *Node, name: []const u8, value: []const u8) !void {
        const vp: ?[*]const u8 = if (value.len == 0) null else value.ptr;
        if (ffi.zhtml_node_set_attribute(self.raw, node, name.ptr, name.len, vp, value.len) != 0) {
            return error.OutOfMemory;
        }
    }

    pub fn removeAttribute(node: *Node, name: []const u8) bool {
        return ffi.zhtml_node_remove_attribute(node, name.ptr, name.len) != 0;
    }

    pub fn getAttribute(node: *const Node, name: []const u8) []const u8 {
        return ffi.zhtml_node_get_attribute(node, name.ptr, name.len).toSlice();
    }

    pub fn setTextContent(self: *Document, node: *Node, text: []const u8) !void {
        const tp: ?[*]const u8 = if (text.len == 0) null else text.ptr;
        if (ffi.zhtml_node_set_text_content(self.raw, node, tp, text.len) != 0) return error.OutOfMemory;
        self.styles.invalidate();
    }

    pub fn setInnerHtml(self: *Document, node: *Node, html: []const u8) !void {
        const hp: ?[*]const u8 = if (html.len == 0) null else html.ptr;
        if (ffi.zhtml_node_set_inner_html(self.raw, node, hp, html.len) != 0) return error.OutOfMemory;
        self.styles.invalidate();
    }

    // --- classList helpers ---
    pub fn classListContains(node: *const Node, cls: []const u8) bool {
        if (cls.len == 0) return false;
        return ffi.zhtml_node_has_class(node, cls.ptr, cls.len) != 0;
    }

    pub fn classListAdd(self: *Document, node: *Node, cls: []const u8) !void {
        if (cls.len == 0 or classListContains(node, cls)) return;
        const cur = getAttribute(node, "class");
        if (cur.len == 0) {
            try self.setAttribute(node, "class", cls);
            return;
        }
        const joined = try std.fmt.allocPrint(self.allocator, "{s} {s}", .{ cur, cls });
        defer self.allocator.free(joined);
        try self.setAttribute(node, "class", joined);
    }

    pub fn classListRemove(self: *Document, node: *Node, cls: []const u8) !void {
        if (cls.len == 0 or !classListContains(node, cls)) return;
        const cur = getAttribute(node, "class");
        var out: std.ArrayList(u8) = .empty;
        defer out.deinit(self.allocator);
        var it = std.mem.tokenizeAny(u8, cur, " \t\n\r\x0C");
        while (it.next()) |tok| {
            if (std.mem.eql(u8, tok, cls)) continue;
            if (out.items.len > 0) try out.append(self.allocator, ' ');
            try out.appendSlice(self.allocator, tok);
        }
        try self.setAttribute(node, "class", out.items);
    }

    pub fn classListToggle(self: *Document, node: *Node, cls: []const u8) !bool {
        if (classListContains(node, cls)) {
            try self.classListRemove(node, cls);
            return false;
        } else {
            try self.classListAdd(node, cls);
            return true;
        }
    }

    // --- Serialization ---
    pub fn serialize(self: *const Document, allocator: std.mem.Allocator) ![]u8 {
        var ptr: ?[*]u8 = null;
        var len: usize = 0;
        if (ffi.zhtml_serialize_document(self.raw, &ptr, &len) != 0) return error.OutOfMemory;
        defer ffi.zhtml_string_destroy(ptr, len);
        if (ptr == null or len == 0) return try allocator.dupe(u8, "");
        return try allocator.dupe(u8, ptr.?[0..len]);
    }

    pub fn outerHtml(allocator: std.mem.Allocator, node: *const Node) ![]u8 {
        var ptr: ?[*]u8 = null;
        var len: usize = 0;
        if (ffi.zhtml_node_outer_html(node, &ptr, &len) != 0) return error.OutOfMemory;
        defer ffi.zhtml_string_destroy(ptr, len);
        if (ptr == null or len == 0) return try allocator.dupe(u8, "");
        return try allocator.dupe(u8, ptr.?[0..len]);
    }

    pub fn innerHtml(allocator: std.mem.Allocator, node: *const Node) ![]u8 {
        var ptr: ?[*]u8 = null;
        var len: usize = 0;
        if (ffi.zhtml_node_inner_html(node, &ptr, &len) != 0) return error.OutOfMemory;
        defer ffi.zhtml_string_destroy(ptr, len);
        if (ptr == null or len == 0) return try allocator.dupe(u8, "");
        return try allocator.dupe(u8, ptr.?[0..len]);
    }

    pub fn textContent(allocator: std.mem.Allocator, node: *const Node) ![]u8 {
        var ptr: ?[*]u8 = null;
        var len: usize = 0;
        if (ffi.zhtml_node_text_content(node, &ptr, &len) != 0) return error.OutOfMemory;
        defer ffi.zhtml_string_destroy(ptr, len);
        if (ptr == null or len == 0) return try allocator.dupe(u8, "");
        return try allocator.dupe(u8, ptr.?[0..len]);
    }

    // --- EventTarget ---
    pub fn addEventListener(
        self: *Document,
        node: *Node,
        event_type: []const u8,
        callback: EventCallback,
        user_ctx: ?*anyopaque,
        capture: bool,
    ) !void {
        try self.events.addEventListener(node, event_type, callback, user_ctx, capture);
    }

    pub fn removeEventListener(
        self: *Document,
        node: *Node,
        event_type: []const u8,
        callback: EventCallback,
        capture: bool,
    ) bool {
        return self.events.removeEventListener(node, event_type, callback, capture);
    }

    pub fn dispatchEvent(self: *Document, target: *Node, event: *Event) !bool {
        return self.events.dispatchEvent(target, event);
    }
};
