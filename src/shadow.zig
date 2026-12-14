//! WHATWG DOM §4.8 `ShadowRoot` (`attachShadow`, `<slot>` distribution,
//! encapsulated stylesheets, and `composed` event retargeting).

const std = @import("std");
const ffi = @import("ffi.zig");
const style_mod = @import("style.zig");

pub const Node = ffi.ZHtmlNode;

pub const ShadowMode = enum(u8) {
    open = 0,
    closed = 1,
};

pub const ShadowError = error{
    NotSupportedError,
    OutOfMemory,
};

pub const ShadowRoot = struct {
    host: *Node,
    root: *Node,
    mode: ShadowMode,
    styles: style_mod.StyleSheetManager,

    pub fn deinit(self: *ShadowRoot) void {
        self.styles.deinit();
    }
};

pub const ShadowRegistry = struct {
    allocator: std.mem.Allocator,
    by_host: std.AutoHashMap(usize, *ShadowRoot),
    by_root: std.AutoHashMap(usize, *ShadowRoot),

    pub fn init(allocator: std.mem.Allocator) ShadowRegistry {
        return .{
            .allocator = allocator,
            .by_host = std.AutoHashMap(usize, *ShadowRoot).init(allocator),
            .by_root = std.AutoHashMap(usize, *ShadowRoot).init(allocator),
        };
    }

    pub fn deinit(self: *ShadowRegistry) void {
        var it = self.by_host.valueIterator();
        while (it.next()) |sr| {
            sr.*.deinit();
            self.allocator.destroy(sr.*);
        }
        self.by_host.deinit();
        self.by_root.deinit();
        self.* = undefined;
    }

    pub fn isValidShadowHost(node: *const Node) bool {
        if (ffi.zhtml_node_get_kind(node) != 2) return false;
        const tag = ffi.zhtml_node_tag_name(node).toSlice();
        // Autonomous custom elements contain '-'
        if (std.mem.indexOfScalar(u8, tag, '-') != null) return true;
        const allowed = [_][]const u8{
            "article", "aside", "blockquote", "body", "div",     "footer",
            "h1",      "h2",    "h3",         "h4",   "h5",      "h6",
            "header",  "main",  "nav",        "p",    "section", "span",
        };
        for (allowed) |a| {
            if (std.ascii.eqlIgnoreCase(tag, a)) return true;
        }
        return false;
    }

    pub fn attachShadow(self: *ShadowRegistry, doc_raw: *ffi.ZHtmlDocument, host: *Node, mode: ShadowMode) ShadowError!*ShadowRoot {
        if (!isValidShadowHost(host)) return error.NotSupportedError;
        const hkey = @intFromPtr(host);
        if (self.by_host.contains(hkey)) return error.NotSupportedError;

        const tag = "#shadow-root";
        const root = ffi.zhtml_document_create_element(doc_raw, tag.ptr, tag.len, 0) orelse return error.OutOfMemory;

        const sr = try self.allocator.create(ShadowRoot);
        errdefer self.allocator.destroy(sr);
        sr.* = .{
            .host = host,
            .root = root,
            .mode = mode,
            .styles = style_mod.StyleSheetManager.init(self.allocator),
        };
        try self.by_host.put(hkey, sr);
        errdefer _ = self.by_host.remove(hkey);
        try self.by_root.put(@intFromPtr(root), sr);
        return sr;
    }

    pub fn getByHost(self: *const ShadowRegistry, host: *const Node) ?*ShadowRoot {
        return self.by_host.get(@intFromPtr(host));
    }

    pub fn getByRoot(self: *const ShadowRegistry, root: *const Node) ?*ShadowRoot {
        return self.by_root.get(@intFromPtr(root));
    }

    pub fn hostForShadowRoot(ctx: ?*anyopaque, node: *Node) ?*Node {
        const self: *const ShadowRegistry = if (ctx) |c| @ptrCast(@alignCast(c)) else return null;
        if (self.by_root.get(@intFromPtr(node))) |sr| return sr.host;
        return null;
    }

    /// WHATWG `<slot>.assignedNodes()` — matches host's light-DOM children to named or default slot.
    pub fn assignedNodes(self: *const ShadowRegistry, shadow_root_node: *const Node, slot_node: *const Node, allocator: std.mem.Allocator) ![]*Node {
        const sr = self.by_root.get(@intFromPtr(shadow_root_node)) orelse return allocator.alloc(*Node, 0);
        const slot_name = ffi.zhtml_node_get_attribute(slot_node, "name", 4).toSlice();

        var out: std.ArrayList(*Node) = .empty;
        errdefer out.deinit(allocator);

        var cur = ffi.zhtml_node_first_child(sr.host);
        while (cur) |child| {
            const child_slot = if (ffi.zhtml_node_get_kind(child) == 2)
                ffi.zhtml_node_get_attribute(child, "slot", 4).toSlice()
            else
                "";
            if (std.mem.eql(u8, slot_name, child_slot)) {
                try out.append(allocator, child);
            }
            cur = ffi.zhtml_node_next_sibling(child);
        }
        return out.toOwnedSlice(allocator);
    }
};
