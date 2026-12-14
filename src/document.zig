//! Unified WHATWG `Document` combining `libzhtml`, `libzcss`, `classList`,
//! DOM mutation, Selectors API, `getComputedStyle`, and `EventTarget`.

const std = @import("std");
const ffi = @import("ffi.zig");
const selectors = @import("selectors.zig");
const style_mod = @import("style.zig");
const events_mod = @import("events.zig");
const observer_mod = @import("observer.zig");
const state_mod = @import("state.zig");
const css_decl = @import("css_decl.zig");
const shadow_mod = @import("shadow.zig");

pub const Node = ffi.ZHtmlNode;
pub const MediaEnv = style_mod.MediaEnv;
pub const ComputedStyle = style_mod.ComputedStyle;
pub const Event = events_mod.Event;
pub const EventCallback = events_mod.EventCallback;
pub const ListenerOptions = events_mod.ListenerOptions;
pub const AbortSignal = events_mod.AbortSignal;
pub const MutationKind = observer_mod.MutationKind;
pub const MutationObserverInit = observer_mod.MutationObserverInit;
pub const MutationRecord = observer_mod.MutationRecord;
pub const MutationCallback = observer_mod.MutationCallback;
pub const StateFlag = state_mod.StateFlag;
pub const ShadowMode = shadow_mod.ShadowMode;
pub const ShadowRoot = shadow_mod.ShadowRoot;

pub const ReadyState = enum(u8) {
    loading = 0,
    interactive = 1,
    complete = 2,
};

pub const Namespace = enum(c_int) {
    html = 0,
    svg = 1,
    mathml = 2,
};

pub const TreeError = error{
    HierarchyRequestError,
    NotFoundError,
    InvalidPosition,
    OutOfMemory,
};

pub const InsertPosition = enum(c_int) {
    beforebegin = 0,
    afterbegin = 1,
    beforeend = 2,
    afterend = 3,
};

pub const DocumentPosition = struct {
    pub const DISCONNECTED: u16 = 0x01;
    pub const PRECEDING: u16 = 0x02;
    pub const FOLLOWING: u16 = 0x04;
    pub const CONTAINS: u16 = 0x08;
    pub const CONTAINED_BY: u16 = 0x10;
    pub const IMPLEMENTATION_SPECIFIC: u16 = 0x20;
};

pub const Document = struct {
    allocator: std.mem.Allocator,
    raw: *ffi.ZHtmlDocument,
    styles: style_mod.StyleSheetManager,
    events: events_mod.EventRegistry,
    observers: observer_mod.MutationRegistry,
    states: state_mod.StateManager,
    shadows: shadow_mod.ShadowRegistry,
    fragments: std.AutoHashMap(usize, void),
    window_node: *Node,
    ready_state: ReadyState = .complete,

    pub fn parse(allocator: std.mem.Allocator, html: []const u8) !Document {
        const ptr: ?[*]const u8 = if (html.len == 0) null else html.ptr;
        const raw = ffi.zhtml_parse_document(ptr, html.len) orelse return error.OutOfMemory;
        errdefer ffi.zhtml_document_destroy(raw);
        const wtag = "#window";
        const win = ffi.zhtml_document_create_element(raw, wtag.ptr, wtag.len, 0) orelse return error.OutOfMemory;
        return .{
            .allocator = allocator,
            .raw = raw,
            .styles = style_mod.StyleSheetManager.init(allocator),
            .events = events_mod.EventRegistry.init(allocator),
            .observers = observer_mod.MutationRegistry.init(allocator),
            .states = state_mod.StateManager.init(allocator),
            .shadows = shadow_mod.ShadowRegistry.init(allocator),
            .fragments = std.AutoHashMap(usize, void).init(allocator),
            .window_node = win,
            .ready_state = .complete,
        };
    }

    pub fn parseFragment(allocator: std.mem.Allocator, html: []const u8, context_tag: []const u8) !Document {
        const ptr: ?[*]const u8 = if (html.len == 0) null else html.ptr;
        const ctx_ptr: ?[*]const u8 = if (context_tag.len == 0) null else context_tag.ptr;
        const raw = ffi.zhtml_parse_fragment(ptr, html.len, ctx_ptr, context_tag.len) orelse return error.OutOfMemory;
        errdefer ffi.zhtml_document_destroy(raw);
        const wtag = "#window";
        const win = ffi.zhtml_document_create_element(raw, wtag.ptr, wtag.len, 0) orelse return error.OutOfMemory;
        return .{
            .allocator = allocator,
            .raw = raw,
            .styles = style_mod.StyleSheetManager.init(allocator),
            .events = events_mod.EventRegistry.init(allocator),
            .observers = observer_mod.MutationRegistry.init(allocator),
            .states = state_mod.StateManager.init(allocator),
            .shadows = shadow_mod.ShadowRegistry.init(allocator),
            .fragments = std.AutoHashMap(usize, void).init(allocator),
            .window_node = win,
            .ready_state = .complete,
        };
    }

    pub fn windowTarget(self: *const Document) *Node {
        return self.window_node;
    }

    pub fn getReadyState(self: *const Document) ReadyState {
        return self.ready_state;
    }

    /// Transitions `document.readyState` and fires WHATWG lifecycle events:
    /// - `readystatechange` on `document`
    /// - `.interactive` -> `DOMContentLoaded` on `document` (bubbles to `window`)
    /// - `.complete` -> `load` on `window`
    pub fn setReadyState(self: *Document, state: ReadyState) !void {
        self.ready_state = state;
        var rsc = Event{
            .type_ptr = "readystatechange",
            .type_len = 16,
            .bubbles = false,
            .cancelable = false,
            .is_trusted = true,
        };
        _ = try self.dispatchEvent(self.root(), &rsc);

        if (state == .interactive) {
            var dcl = Event{
                .type_ptr = "DOMContentLoaded",
                .type_len = 16,
                .bubbles = true,
                .cancelable = false,
                .is_trusted = true,
            };
            _ = try self.dispatchEvent(self.root(), &dcl);
        } else if (state == .complete) {
            var ld = Event{
                .type_ptr = "load",
                .type_len = 4,
                .bubbles = false,
                .cancelable = false,
                .is_trusted = true,
            };
            _ = try self.dispatchEvent(self.window_node, &ld);
        }
    }

    pub fn deinit(self: *Document) void {
        self.shadows.deinit();
        self.states.deinit();
        self.observers.deinit();
        self.fragments.deinit();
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

    // --- Selectors API (state-aware via Document.states vtable) ---
    pub fn querySelector(self: *const Document, selector_css: []const u8) selectors.Error!?*Node {
        return selectors.querySelectorWithVTable(self.root(), selector_css, self.states.domVTable(), @ptrCast(@constCast(&self.states)));
    }

    pub fn querySelectorAll(self: *const Document, allocator: std.mem.Allocator, selector_css: []const u8) selectors.Error![]*Node {
        return selectors.querySelectorAllWithVTable(allocator, self.root(), selector_css, self.states.domVTable(), @ptrCast(@constCast(&self.states)));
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

    pub fn matchesWithState(self: *const Document, node: *const Node, selector_css: []const u8) selectors.Error!bool {
        return selectors.matchesWithVTable(node, selector_css, self.states.domVTable(), @ptrCast(@constCast(&self.states)));
    }

    pub fn closest(node: *Node, selector_css: []const u8) selectors.Error!?*Node {
        return selectors.closest(node, selector_css);
    }

    // --- Stylesheets, Dynamic States, Writable CSSStyleDeclaration & Computed Style ---
    pub fn addStylesheet(self: *Document, css: []const u8) !void {
        try self.styles.addStylesheet(css);
    }

    pub fn getComputedStyle(self: *Document, node: *const Node, env: MediaEnv) !ComputedStyle {
        return self.styles.computeStyleWithVTable(self.root(), node, env, self.states.domVTable(), @ptrCast(&self.states));
    }

    pub fn setState(self: *Document, node: *const Node, mask: u16, enabled: bool) !void {
        try self.states.setState(node, mask, enabled);
    }

    pub fn hasState(self: *const Document, node: *const Node, mask: u16) bool {
        return self.states.hasState(node, mask);
    }

    pub fn setFocus(self: *Document, node_opt: ?*Node) !void {
        try self.states.setFocus(node_opt);
    }

    pub fn activeElement(self: *const Document) ?*Node {
        return self.states.active_element;
    }

    pub fn styleSetProperty(self: *Document, node: *Node, prop: []const u8, value: []const u8, important: bool) !void {
        const new_css = try css_decl.buildSetProperty(self.allocator, node, prop, value, important);
        defer self.allocator.free(new_css);
        try self.setAttribute(node, "style", new_css);
    }

    pub fn styleRemoveProperty(self: *Document, node: *Node, prop: []const u8) !bool {
        const res = try css_decl.buildRemoveProperty(self.allocator, node, prop);
        defer self.allocator.free(res.new_css);
        if (res.removed) {
            try self.setAttribute(node, "style", res.new_css);
        }
        return res.removed;
    }

    pub fn styleGetPropertyValue(allocator: std.mem.Allocator, node: *const Node, prop: []const u8) ![]u8 {
        return css_decl.getPropertyValue(allocator, node, prop);
    }

    pub fn styleGetPropertyPriority(allocator: std.mem.Allocator, node: *const Node, prop: []const u8) ![]const u8 {
        return css_decl.getPropertyPriority(allocator, node, prop);
    }

    pub fn setFormValue(self: *Document, node: *const Node, value: []const u8) !void {
        try self.states.setFormValue(node, value);
    }

    pub fn getFormValue(self: *const Document, node: *const Node) []const u8 {
        return self.states.getFormValue(node);
    }

    pub fn resetForm(self: *Document, form_node: *const Node) void {
        self.states.resetForm(form_node);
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

    /// Creates a WHATWG `DocumentFragment` node. Inserting it into a parent
    /// atomically moves all its children and leaves the fragment empty.
    pub fn createDocumentFragment(self: *Document) !*Node {
        const tag = "#document-fragment";
        const frag = ffi.zhtml_document_create_element(self.raw, tag.ptr, tag.len, 0) orelse return error.OutOfMemory;
        try self.fragments.put(@intFromPtr(frag), {});
        return frag;
    }

    pub fn isDocumentFragment(self: *const Document, node: *const Node) bool {
        return self.fragments.contains(@intFromPtr(node));
    }

    pub fn cloneNode(self: *Document, node: *const Node, deep: bool) !*Node {
        const cloned = ffi.zhtml_document_clone_node(self.raw, node, if (deep) 1 else 0) orelse return error.OutOfMemory;
        if (self.isDocumentFragment(node)) {
            try self.fragments.put(@intFromPtr(cloned), {});
        }
        return cloned;
    }

    /// WHATWG `Node.prototype.contains(other)` — true if `ancestor == descendant` or is an ancestor.
    pub fn contains(ancestor: *const Node, descendant: *const Node) bool {
        var cur: ?*const Node = descendant;
        while (cur) |n| {
            if (n == ancestor) return true;
            cur = ffi.zhtml_node_parent(n);
        }
        return false;
    }

    /// WHATWG `Node.prototype.isConnected` — true if connected to `self.root()`.
    pub fn isConnected(self: *const Document, node: *const Node) bool {
        return contains(self.root(), node);
    }

    /// WHATWG `Node.prototype.compareDocumentPosition(other)`.
    pub fn compareDocumentPosition(self: *const Document, a: *const Node, b: *const Node) u16 {
        if (a == b) return 0;
        if (contains(a, b)) return DocumentPosition.CONTAINED_BY | DocumentPosition.FOLLOWING;
        if (contains(b, a)) return DocumentPosition.CONTAINS | DocumentPosition.PRECEDING;

        // Collect ancestor chains to root
        var chain_a: std.ArrayList(*const Node) = .empty;
        defer chain_a.deinit(self.allocator);
        var cur: ?*const Node = a;
        while (cur) |n| {
            chain_a.append(self.allocator, n) catch break;
            cur = ffi.zhtml_node_parent(n);
        }

        var chain_b: std.ArrayList(*const Node) = .empty;
        defer chain_b.deinit(self.allocator);
        cur = b;
        while (cur) |n| {
            chain_b.append(self.allocator, n) catch break;
            cur = ffi.zhtml_node_parent(n);
        }

        if (chain_a.items.len == 0 or chain_b.items.len == 0 or
            chain_a.items[chain_a.items.len - 1] != chain_b.items[chain_b.items.len - 1])
        {
            const dir: u16 = if (@intFromPtr(a) < @intFromPtr(b)) DocumentPosition.FOLLOWING else DocumentPosition.PRECEDING;
            return DocumentPosition.DISCONNECTED | DocumentPosition.IMPLEMENTATION_SPECIFIC | dir;
        }

        var ia = chain_a.items.len - 1;
        var ib = chain_b.items.len - 1;
        while (ia > 0 and ib > 0 and chain_a.items[ia - 1] == chain_b.items[ib - 1]) {
            ia -= 1;
            ib -= 1;
        }
        // chain_a[ia - 1] and chain_b[ib - 1] are distinct siblings under the same parent
        const sib_a = chain_a.items[ia - 1];
        const sib_b = chain_b.items[ib - 1];
        var scan = ffi.zhtml_node_next_sibling(sib_a);
        while (scan) |s| {
            if (s == sib_b) return DocumentPosition.FOLLOWING;
            scan = ffi.zhtml_node_next_sibling(s);
        }
        return DocumentPosition.PRECEDING;
    }

    pub fn appendChildChecked(self: *Document, parent: *Node, child: *Node) TreeError!void {
        if (contains(child, parent)) return error.HierarchyRequestError;
        const prev_last = ffi.zhtml_node_last_child(parent);
        if (self.isDocumentFragment(child)) {
            var added: std.ArrayList(*Node) = .empty;
            defer added.deinit(self.allocator);
            while (ffi.zhtml_node_first_child(child)) |fc| {
                if (contains(fc, parent)) return error.HierarchyRequestError;
                _ = ffi.zhtml_node_append_child(parent, fc);
                if (self.observers.hasActive()) added.append(self.allocator, fc) catch {};
            }
            if (added.items.len > 0) {
                self.observers.recordChildList(parent, added.items, &.{}, prev_last, null);
            }
        } else {
            _ = ffi.zhtml_node_append_child(parent, child);
            if (self.observers.hasActive()) {
                const one = [_]*Node{child};
                self.observers.recordChildList(parent, &one, &.{}, prev_last, null);
            }
        }
        self.styles.invalidate();
    }

    pub fn insertBeforeChecked(self: *Document, parent: *Node, child: *Node, ref: ?*Node) TreeError!void {
        if (contains(child, parent)) return error.HierarchyRequestError;
        if (ref) |r| {
            if (ffi.zhtml_node_parent(r) != parent) return error.NotFoundError;
            if (r == child) return;
        }
        const prev_sib = if (ref) |r| ffi.zhtml_node_prev_sibling(r) else ffi.zhtml_node_last_child(parent);
        if (self.isDocumentFragment(child)) {
            var added: std.ArrayList(*Node) = .empty;
            defer added.deinit(self.allocator);
            while (ffi.zhtml_node_first_child(child)) |fc| {
                if (contains(fc, parent)) return error.HierarchyRequestError;
                _ = ffi.zhtml_node_insert_before(parent, fc, ref);
                if (self.observers.hasActive()) added.append(self.allocator, fc) catch {};
            }
            if (added.items.len > 0) {
                self.observers.recordChildList(parent, added.items, &.{}, prev_sib, ref);
            }
        } else {
            _ = ffi.zhtml_node_insert_before(parent, child, ref);
            if (self.observers.hasActive()) {
                const one = [_]*Node{child};
                self.observers.recordChildList(parent, &one, &.{}, prev_sib, ref);
            }
        }
        self.styles.invalidate();
    }

    pub fn removeChildChecked(self: *Document, parent: *Node, child: *Node) TreeError!void {
        if (ffi.zhtml_node_parent(child) != parent) return error.NotFoundError;
        const prev_sib = ffi.zhtml_node_prev_sibling(child);
        const next_sib = ffi.zhtml_node_next_sibling(child);
        _ = ffi.zhtml_node_remove_child(parent, child);
        if (self.observers.hasActive()) {
            const one = [_]*Node{child};
            self.observers.recordChildList(parent, &.{}, &one, prev_sib, next_sib);
        }
        self.styles.invalidate();
    }

    pub fn replaceChild(self: *Document, parent: *Node, new_child: *Node, old_child: *Node) TreeError!*Node {
        if (ffi.zhtml_node_parent(old_child) != parent) return error.NotFoundError;
        if (contains(new_child, parent)) return error.HierarchyRequestError;
        if (new_child == old_child) return old_child;
        try self.insertBeforeChecked(parent, new_child, old_child);
        _ = ffi.zhtml_node_remove_child(parent, old_child);
        self.styles.invalidate();
        return old_child;
    }

    pub fn appendChild(self: *Document, parent: *Node, child: *Node) void {
        self.appendChildChecked(parent, child) catch {};
    }

    pub fn insertBefore(self: *Document, parent: *Node, child: *Node, ref: ?*Node) void {
        self.insertBeforeChecked(parent, child, ref) catch {};
    }

    pub fn removeChild(self: *Document, parent: *Node, child: *Node) void {
        self.removeChildChecked(parent, child) catch {};
    }

    /// WHATWG `Element.prototype.insertAdjacentHTML(position, text)`.
    pub fn insertAdjacentHTML(self: *Document, node: *Node, pos: InsertPosition, html: []const u8) TreeError!void {
        const ctx_node: *const Node = switch (pos) {
            .beforebegin, .afterend => ffi.zhtml_node_parent(node) orelse return error.HierarchyRequestError,
            .afterbegin, .beforeend => node,
        };
        const ctx_tag_raw = ffi.zhtml_node_tag_name(ctx_node).toSlice();
        const ctx_tag = if (ctx_tag_raw.len > 0) ctx_tag_raw else "div";

        const hp: ?[*]const u8 = if (html.len == 0) null else html.ptr;
        const frag_doc = ffi.zhtml_parse_fragment(hp, html.len, ctx_tag.ptr, ctx_tag.len) orelse return error.OutOfMemory;
        defer ffi.zhtml_document_destroy(frag_doc);

        const frag_root = ffi.zhtml_document_html(frag_doc) orelse ffi.zhtml_document_root(frag_doc) orelse return;
        var cloned_nodes: std.ArrayList(*Node) = .empty;
        defer cloned_nodes.deinit(self.allocator);

        var cur = ffi.zhtml_node_first_child(frag_root);
        while (cur) |ch| {
            const c = ffi.zhtml_document_clone_node(self.raw, ch, 1) orelse return error.OutOfMemory;
            try cloned_nodes.append(self.allocator, c);
            cur = ffi.zhtml_node_next_sibling(ch);
        }

        switch (pos) {
            .beforebegin => {
                const parent = ffi.zhtml_node_parent(node) orelse return error.HierarchyRequestError;
                for (cloned_nodes.items) |c| try self.insertBeforeChecked(parent, c, node);
            },
            .afterbegin => {
                const first = ffi.zhtml_node_first_child(node);
                for (cloned_nodes.items) |c| try self.insertBeforeChecked(node, c, first);
            },
            .beforeend => {
                for (cloned_nodes.items) |c| try self.appendChildChecked(node, c);
            },
            .afterend => {
                const parent = ffi.zhtml_node_parent(node) orelse return error.HierarchyRequestError;
                const next = ffi.zhtml_node_next_sibling(node);
                for (cloned_nodes.items) |c| try self.insertBeforeChecked(parent, c, next);
            },
        }
    }

    /// WHATWG `Node.prototype.normalize()` — removes empty text nodes and merges adjacent text siblings.
    pub fn normalize(self: *Document, root_node: *Node) !void {
        var cur = ffi.zhtml_node_first_child(root_node);
        while (cur) |child| {
            const next = ffi.zhtml_node_next_sibling(child);
            const kind = ffi.zhtml_node_get_kind(child);
            if (kind == 3) { // text
                const d = ffi.zhtml_node_data(child).toSlice();
                if (d.len == 0) {
                    _ = ffi.zhtml_node_remove_child(root_node, child);
                    cur = next;
                    continue;
                }
                // Check if next sibling(s) are also text nodes
                var scan = next;
                var has_adj = false;
                while (scan) |s| {
                    if (ffi.zhtml_node_get_kind(s) != 3) break;
                    has_adj = true;
                    scan = ffi.zhtml_node_next_sibling(s);
                }
                if (has_adj) {
                    var merged: std.ArrayList(u8) = .empty;
                    defer merged.deinit(self.allocator);
                    try merged.appendSlice(self.allocator, d);
                    var rm = next;
                    while (rm) |s| {
                        if (ffi.zhtml_node_get_kind(s) != 3) break;
                        const after = ffi.zhtml_node_next_sibling(s);
                        try merged.appendSlice(self.allocator, ffi.zhtml_node_data(s).toSlice());
                        _ = ffi.zhtml_node_remove_child(root_node, s);
                        rm = after;
                    }
                    const replacement = try self.createTextNode(merged.items);
                    _ = ffi.zhtml_node_insert_before(root_node, replacement, child);
                    _ = ffi.zhtml_node_remove_child(root_node, child);
                    cur = ffi.zhtml_node_next_sibling(replacement);
                    continue;
                }
            } else if (kind == 2 or kind == 0) {
                try self.normalize(child);
            }
            cur = next;
        }
    }

    /// WHATWG `getElementsByTagName` (case-insensitive for HTML; `"*"` matches all elements).
    pub fn getElementsByTagName(root_node: *Node, allocator: std.mem.Allocator, tag: []const u8) ![]*Node {
        var out: std.ArrayList(*Node) = .empty;
        errdefer out.deinit(allocator);
        try collectByTag(root_node, allocator, tag, &out);
        return out.toOwnedSlice(allocator);
    }

    fn collectByTag(node: *Node, allocator: std.mem.Allocator, tag: []const u8, out: *std.ArrayList(*Node)) !void {
        const is_wild = std.mem.eql(u8, tag, "*");
        var cur = ffi.zhtml_node_first_child(node);
        while (cur) |child| {
            if (ffi.zhtml_node_get_kind(child) == 2) {
                if (is_wild or std.ascii.eqlIgnoreCase(ffi.zhtml_node_tag_name(child).toSlice(), tag)) {
                    try out.append(allocator, child);
                }
            }
            try collectByTag(child, allocator, tag, out);
            cur = ffi.zhtml_node_next_sibling(child);
        }
    }

    /// WHATWG `getElementsByClassName` (space-separated AND match).
    pub fn getElementsByClassName(root_node: *Node, allocator: std.mem.Allocator, classes: []const u8) ![]*Node {
        var out: std.ArrayList(*Node) = .empty;
        errdefer out.deinit(allocator);
        var tokens: std.ArrayList([]const u8) = .empty;
        defer tokens.deinit(allocator);
        var it = std.mem.tokenizeAny(u8, classes, " \t\n\r\x0C");
        while (it.next()) |tok| try tokens.append(allocator, tok);
        if (tokens.items.len == 0) return out.toOwnedSlice(allocator);
        try collectByClasses(root_node, allocator, tokens.items, &out);
        return out.toOwnedSlice(allocator);
    }

    fn collectByClasses(node: *Node, allocator: std.mem.Allocator, tokens: []const []const u8, out: *std.ArrayList(*Node)) !void {
        var cur = ffi.zhtml_node_first_child(node);
        while (cur) |child| {
            if (ffi.zhtml_node_get_kind(child) == 2) {
                var all_ok = true;
                for (tokens) |cls| {
                    if (ffi.zhtml_node_has_class(child, cls.ptr, cls.len) == 0) {
                        all_ok = false;
                        break;
                    }
                }
                if (all_ok) try out.append(allocator, child);
            }
            try collectByClasses(child, allocator, tokens, out);
            cur = ffi.zhtml_node_next_sibling(child);
        }
    }

    pub fn setAttribute(self: *Document, node: *Node, name: []const u8, value: []const u8) !void {
        const old_val: ?[]const u8 = if (self.observers.hasActive()) blk: {
            const prev = ffi.zhtml_node_get_attribute(node, name.ptr, name.len);
            break :blk if (prev.len > 0) prev.toSlice() else null;
        } else null;
        const vp: ?[*]const u8 = if (value.len == 0) null else value.ptr;
        if (ffi.zhtml_node_set_attribute(self.raw, node, name.ptr, name.len, vp, value.len) != 0) {
            return error.OutOfMemory;
        }
        if (self.observers.hasActive()) {
            self.observers.recordAttribute(node, name, old_val);
        }
    }

    pub fn removeAttribute(node: *Node, name: []const u8) bool {
        return ffi.zhtml_node_remove_attribute(node, name.ptr, name.len) != 0;
    }

    pub fn getAttribute(node: *const Node, name: []const u8) []const u8 {
        return ffi.zhtml_node_get_attribute(node, name.ptr, name.len).toSlice();
    }

    pub fn setTextContent(self: *Document, node: *Node, text: []const u8) !void {
        var old_text: ?[]u8 = null;
        defer if (old_text) |ot| self.allocator.free(ot);
        if (self.observers.hasActive()) {
            old_text = textContent(self.allocator, node) catch null;
        }
        const tp: ?[*]const u8 = if (text.len == 0) null else text.ptr;
        if (ffi.zhtml_node_set_text_content(self.raw, node, tp, text.len) != 0) return error.OutOfMemory;
        if (self.observers.hasActive()) {
            self.observers.recordCharacterData(node, old_text orelse "");
        }
        self.styles.invalidate();
    }

    pub fn setInnerHtml(self: *Document, node: *Node, html: []const u8) !void {
        const hp: ?[*]const u8 = if (html.len == 0) null else html.ptr;
        if (ffi.zhtml_node_set_inner_html(self.raw, node, hp, html.len) != 0) return error.OutOfMemory;
        if (self.observers.hasActive()) {
            var added: std.ArrayList(*Node) = .empty;
            defer added.deinit(self.allocator);
            var cur = ffi.zhtml_node_first_child(node);
            while (cur) |ch| {
                added.append(self.allocator, ch) catch {};
                cur = ffi.zhtml_node_next_sibling(ch);
            }
            self.observers.recordChildList(node, added.items, &.{}, null, null);
        }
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

    pub fn addEventListenerEx(
        self: *Document,
        node: *Node,
        event_type: []const u8,
        callback: EventCallback,
        user_ctx: ?*anyopaque,
        opts: ListenerOptions,
    ) !void {
        try self.events.addEventListenerEx(node, event_type, callback, user_ctx, opts);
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

    // --- Shadow DOM (WHATWG DOM §4.8) ---
    pub fn attachShadow(self: *Document, host: *Node, mode: ShadowMode) shadow_mod.ShadowError!*ShadowRoot {
        return self.shadows.attachShadow(self.raw, host, mode);
    }

    pub fn getShadowRoot(self: *const Document, host: *const Node) ?*ShadowRoot {
        const sr = self.shadows.getByHost(host) orelse return null;
        return if (sr.mode == .open) sr else null;
    }

    pub fn getShadowComputedStyle(self: *Document, sr: *ShadowRoot, node: *const Node, env: MediaEnv) !ComputedStyle {
        return sr.styles.computeStyleWithVTable(sr.root, node, env, self.states.domVTable(), @ptrCast(&self.states));
    }

    pub fn slotAssignedNodes(self: *const Document, shadow_root_node: *const Node, slot_node: *const Node, allocator: std.mem.Allocator) ![]*Node {
        return self.shadows.assignedNodes(shadow_root_node, slot_node, allocator);
    }

    pub fn composedPath(self: *const Document, allocator: std.mem.Allocator, target: *Node) ![]*Node {
        return self.events.buildPath(allocator, target, self.root(), self.window_node);
    }

    pub fn dispatchEvent(self: *Document, target: *Node, event: *Event) !bool {
        return self.events.dispatchEventFull(
            target,
            event,
            self.root(),
            self.window_node,
            shadow_mod.ShadowRegistry.hostForShadowRoot,
            @ptrCast(&self.shadows),
        );
    }
};
