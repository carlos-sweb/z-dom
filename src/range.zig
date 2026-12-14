//! WHATWG DOM §5 `Range` implementation:
//! `setStart`, `setEnd`, `collapse`, `selectNode`, `selectNodeContents`,
//! `deleteContents`, `extractContents`, `cloneContents`, `insertNode`,
//! `createContextualFragment`, and `toString`.

const std = @import("std");
const ffi = @import("ffi.zig");
const doc_mod = @import("document.zig");

pub const Node = ffi.ZHtmlNode;
pub const Document = doc_mod.Document;

pub const Range = struct {
    start_container: *Node,
    start_offset: usize = 0,
    end_container: *Node,
    end_offset: usize = 0,

    pub fn init(root: *Node) Range {
        return .{
            .start_container = root,
            .start_offset = 0,
            .end_container = root,
            .end_offset = 0,
        };
    }

    pub fn collapsed(self: *const Range) bool {
        return self.start_container == self.end_container and self.start_offset == self.end_offset;
    }

    pub fn setStart(self: *Range, node: *Node, offset: usize) void {
        self.start_container = node;
        self.start_offset = offset;
    }

    pub fn setEnd(self: *Range, node: *Node, offset: usize) void {
        self.end_container = node;
        self.end_offset = offset;
    }

    pub fn collapse(self: *Range, to_start: bool) void {
        if (to_start) {
            self.end_container = self.start_container;
            self.end_offset = self.start_offset;
        } else {
            self.start_container = self.end_container;
            self.start_offset = self.end_offset;
        }
    }

    pub fn selectNode(self: *Range, node: *Node) !void {
        const parent = ffi.zhtml_node_parent(node) orelse return error.InvalidNode;
        var idx: usize = 0;
        var cur = ffi.zhtml_node_first_child(parent);
        while (cur) |ch| : (idx += 1) {
            if (ch == node) {
                self.start_container = parent;
                self.start_offset = idx;
                self.end_container = parent;
                self.end_offset = idx + 1;
                return;
            }
            cur = ffi.zhtml_node_next_sibling(ch);
        }
        return error.InvalidNode;
    }

    pub fn selectNodeContents(self: *Range, node: *Node) void {
        self.start_container = node;
        self.start_offset = 0;
        self.end_container = node;
        if (ffi.zhtml_node_get_kind(node) == 3) {
            self.end_offset = ffi.zhtml_node_data(node).len;
        } else {
            var count: usize = 0;
            var cur = ffi.zhtml_node_first_child(node);
            while (cur) |ch| {
                count += 1;
                cur = ffi.zhtml_node_next_sibling(ch);
            }
            self.end_offset = count;
        }
    }

    fn childAt(parent: *Node, index: usize) ?*Node {
        var i: usize = 0;
        var cur = ffi.zhtml_node_first_child(parent);
        while (cur) |ch| : (i += 1) {
            if (i == index) return ch;
            cur = ffi.zhtml_node_next_sibling(ch);
        }
        return null;
    }

    pub fn insertNode(self: *Range, doc: *Document, node: *Node) !void {
        const ref = childAt(self.start_container, self.start_offset);
        try doc.insertBeforeChecked(self.start_container, node, ref);
    }

    pub fn deleteContents(self: *Range, doc: *Document) !void {
        if (self.collapsed()) return;
        if (self.start_container == self.end_container) {
            if (ffi.zhtml_node_get_kind(self.start_container) == 3) {
                const text = ffi.zhtml_node_data(self.start_container).toSlice();
                const s = @min(self.start_offset, text.len);
                const e = @min(self.end_offset, text.len);
                if (e > s) {
                    const out = try doc.allocator.alloc(u8, text.len - (e - s));
                    defer doc.allocator.free(out);
                    @memcpy(out[0..s], text[0..s]);
                    @memcpy(out[s..], text[e..]);
                    const parent = ffi.zhtml_node_parent(self.start_container) orelse return;
                    const repl = try doc.createTextNode(out);
                    _ = try doc.replaceChild(parent, repl, self.start_container);
                    self.start_container = repl;
                    self.end_container = repl;
                }
            } else {
                var i: usize = self.start_offset;
                while (i < self.end_offset) : (i += 1) {
                    const ch = childAt(self.start_container, self.start_offset) orelse break;
                    try doc.removeChildChecked(self.start_container, ch);
                }
            }
            self.collapse(true);
        }
    }

    pub fn extractContents(self: *Range, doc: *Document) !*Node {
        const frag = try doc.createDocumentFragment();
        if (self.collapsed()) return frag;
        if (self.start_container == self.end_container) {
            if (ffi.zhtml_node_get_kind(self.start_container) == 3) {
                const text = ffi.zhtml_node_data(self.start_container).toSlice();
                const s = @min(self.start_offset, text.len);
                const e = @min(self.end_offset, text.len);
                if (e > s) {
                    try doc.appendChildChecked(frag, try doc.createTextNode(text[s..e]));
                    try self.deleteContents(doc);
                }
            } else {
                var i: usize = self.start_offset;
                while (i < self.end_offset) : (i += 1) {
                    const ch = childAt(self.start_container, self.start_offset) orelse break;
                    try doc.appendChildChecked(frag, ch);
                }
                self.collapse(true);
            }
        }
        return frag;
    }

    pub fn cloneContents(self: *const Range, doc: *Document) !*Node {
        const frag = try doc.createDocumentFragment();
        if (self.collapsed()) return frag;
        if (self.start_container == self.end_container) {
            if (ffi.zhtml_node_get_kind(self.start_container) == 3) {
                const text = ffi.zhtml_node_data(self.start_container).toSlice();
                const s = @min(self.start_offset, text.len);
                const e = @min(self.end_offset, text.len);
                if (e > s) {
                    try doc.appendChildChecked(frag, try doc.createTextNode(text[s..e]));
                }
            } else {
                var i: usize = self.start_offset;
                while (i < self.end_offset) : (i += 1) {
                    const ch = childAt(self.start_container, i) orelse break;
                    try doc.appendChildChecked(frag, try doc.cloneNode(ch, true));
                }
            }
        }
        return frag;
    }

    pub fn createContextualFragment(self: *const Range, doc: *Document, html: []const u8) !*Node {
        const ctx_tag_raw = ffi.zhtml_node_tag_name(self.start_container).toSlice();
        const ctx_tag = if (ctx_tag_raw.len > 0) ctx_tag_raw else "div";
        const hp: ?[*]const u8 = if (html.len == 0) null else html.ptr;
        const parsed = ffi.zhtml_parse_fragment(hp, html.len, ctx_tag.ptr, ctx_tag.len) orelse return error.OutOfMemory;
        defer ffi.zhtml_document_destroy(parsed);

        const frag = try doc.createDocumentFragment();
        const froot = ffi.zhtml_document_html(parsed) orelse ffi.zhtml_document_root(parsed) orelse return frag;
        var cur = ffi.zhtml_node_first_child(froot);
        while (cur) |ch| {
            const c = ffi.zhtml_document_clone_node(doc.raw, ch, 1) orelse return error.OutOfMemory;
            try doc.appendChildChecked(frag, c);
            cur = ffi.zhtml_node_next_sibling(ch);
        }
        return frag;
    }

    pub fn toString(self: *const Range, allocator: std.mem.Allocator) ![]u8 {
        if (self.collapsed()) return allocator.dupe(u8, "");
        if (self.start_container == self.end_container) {
            if (ffi.zhtml_node_get_kind(self.start_container) == 3) {
                const text = ffi.zhtml_node_data(self.start_container).toSlice();
                const s = @min(self.start_offset, text.len);
                const e = @min(self.end_offset, text.len);
                return allocator.dupe(u8, text[s..e]);
            }
            var out: std.ArrayList(u8) = .empty;
            errdefer out.deinit(allocator);
            var i: usize = self.start_offset;
            while (i < self.end_offset) : (i += 1) {
                const ch = childAt(self.start_container, i) orelse break;
                const t = try Document.textContent(allocator, ch);
                defer allocator.free(t);
                try out.appendSlice(allocator, t);
            }
            return out.toOwnedSlice(allocator);
        }
        return allocator.dupe(u8, "");
    }
};
