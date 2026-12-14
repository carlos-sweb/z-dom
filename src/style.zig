//! CSSOM `getComputedStyle` engine: extracts `<style>` tags + external stylesheets,
//! caches `zcss_cascade_index`, and resolves full ancestor inheritance + inline `style="..."`.

const std = @import("std");
const ffi = @import("ffi.zig");

pub const Node = ffi.ZHtmlNode;

pub const MediaEnv = struct {
    media_type: []const u8 = "screen",
    width_px: f64 = 1280.0,
    height_px: f64 = 720.0,

    pub fn eql(a: MediaEnv, b: MediaEnv) bool {
        return std.mem.eql(u8, a.media_type, b.media_type) and
            a.width_px == b.width_px and
            a.height_px == b.height_px;
    }

    pub fn toFfi(self: MediaEnv) ffi.ZCssMediaEnv {
        return .{
            .media_type = if (self.media_type.len == 0) null else self.media_type.ptr,
            .media_type_len = self.media_type.len,
            .width_px = self.width_px,
            .height_px = self.height_px,
        };
    }
};

pub const Color = struct {
    r: f32,
    g: f32,
    b: f32,
    a: f32,
};

pub const ComputedStyle = struct {
    handle: *ffi.ZCssComputed,

    pub fn deinit(self: *ComputedStyle) void {
        ffi.zcss_computed_style_destroy(self.handle);
        self.* = undefined;
    }

    pub fn getColor(self: *const ComputedStyle, prop: []const u8) ?Color {
        var c: Color = undefined;
        const rc = ffi.zcss_computed_get_color(self.handle, prop.ptr, prop.len, &c.r, &c.g, &c.b, &c.a);
        return if (rc == 0) c else null;
    }

    pub fn getLengthPx(self: *const ComputedStyle, prop: []const u8) ?f64 {
        var px: f64 = 0;
        const rc = ffi.zcss_computed_get_length_px(self.handle, prop.ptr, prop.len, &px);
        return if (rc == 0) px else null;
    }

    pub fn getRaw(self: *const ComputedStyle, allocator: std.mem.Allocator, prop: []const u8) !?[]u8 {
        var ptr: ?[*]u8 = null;
        var len: usize = 0;
        const rc = ffi.zcss_computed_get_raw(self.handle, prop.ptr, prop.len, &ptr, &len);
        if (rc != 0) return null;
        defer ffi.zcss_string_destroy(ptr, len);
        if (ptr == null or len == 0) return try allocator.dupe(u8, "");
        return try allocator.dupe(u8, ptr.?[0..len]);
    }
};

pub const StyleSheetManager = struct {
    allocator: std.mem.Allocator,
    external_sheets: std.ArrayList([]u8) = .empty,
    cached_css: ?[]u8 = null,
    cssom: ?*ffi.ZCssCssom = null,
    index: ?*ffi.ZCssCascadeIndex = null,
    cached_env: MediaEnv = .{},
    dirty: bool = true,

    pub fn init(allocator: std.mem.Allocator) StyleSheetManager {
        return .{ .allocator = allocator };
    }

    pub fn deinit(self: *StyleSheetManager) void {
        self.invalidateCache();
        for (self.external_sheets.items) |s| self.allocator.free(s);
        self.external_sheets.deinit(self.allocator);
        self.* = undefined;
    }

    pub fn invalidate(self: *StyleSheetManager) void {
        self.dirty = true;
    }

    fn invalidateCache(self: *StyleSheetManager) void {
        if (self.index) |idx| {
            ffi.zcss_cascade_index_destroy(idx);
            self.index = null;
        }
        if (self.cssom) |om| {
            ffi.zcss_cssom_destroy(om);
            self.cssom = null;
        }
        if (self.cached_css) |buf| {
            self.allocator.free(buf);
            self.cached_css = null;
        }
    }

    pub fn addStylesheet(self: *StyleSheetManager, css: []const u8) !void {
        const copy = try self.allocator.dupe(u8, css);
        errdefer self.allocator.free(copy);
        try self.external_sheets.append(self.allocator, copy);
        self.dirty = true;
    }

    fn ensureIndex(self: *StyleSheetManager, root: *const Node, env: MediaEnv) !*ffi.ZCssCascadeIndex {
        if (!self.dirty and self.index != null and self.cached_env.eql(env)) {
            return self.index.?;
        }
        self.invalidateCache();

        var combined: std.ArrayList(u8) = .empty;
        errdefer combined.deinit(self.allocator);

        // 1. Collect all <style> elements in document order
        try collectStyleTags(self.allocator, root, &combined, 0);

        // 2. Append externally added stylesheets in registration order
        for (self.external_sheets.items) |sheet| {
            if (combined.items.len > 0) try combined.append(self.allocator, '\n');
            try combined.appendSlice(self.allocator, sheet);
        }

        // Keep backing CSS buffer alive for the entire lifetime of cssom + index
        // (z-css uses zero-copy slices into clean ASCII input).
        const owned_css = try combined.toOwnedSlice(self.allocator);
        errdefer self.allocator.free(owned_css);

        const css_ptr: ?[*]const u8 = if (owned_css.len == 0) null else owned_css.ptr;
        const om = ffi.zcss_cssom_parse(css_ptr, owned_css.len) orelse return error.OutOfMemory;
        errdefer ffi.zcss_cssom_destroy(om);

        const c_env = env.toFfi();
        const idx = ffi.zcss_cascade_index_create(om, &c_env) orelse return error.OutOfMemory;
        self.cached_css = owned_css;
        self.cssom = om;
        self.index = idx;
        self.cached_env = env;
        self.dirty = false;
        return idx;
    }

    /// Compute style for `node`, walking its full element ancestor chain so inherited
    /// properties (`color`, `font-size`, `--*` custom properties) propagate accurately,
    /// and applying each node's inline `style="..."` attribute automatically.
    pub fn computeStyle(self: *StyleSheetManager, root: *const Node, node: *const Node, env: MediaEnv) !ComputedStyle {
        return self.computeStyleWithVTable(root, node, env, ffi.zhtml_get_dom_vtable(), null);
    }

    pub fn computeStyleWithVTable(
        self: *StyleSheetManager,
        root: *const Node,
        node: *const Node,
        env: MediaEnv,
        vt: *const ffi.ZHtmlDomVTable,
        ctx: ?*anyopaque,
    ) !ComputedStyle {
        const idx = try self.ensureIndex(root, env);

        // Build ancestor chain [top_element, ..., node]
        var chain: std.ArrayList(*const Node) = .empty;
        defer chain.deinit(self.allocator);

        var cur: ?*const Node = node;
        var hops: usize = 0;
        while (cur) |n| : (hops += 1) {
            if (hops > 512) break;
            if (ffi.zhtml_node_get_kind(n) == 2) {
                try chain.append(self.allocator, n);
            }
            cur = ffi.zhtml_node_parent(n);
        }
        if (chain.items.len == 0) return error.InvalidNode;

        var parent_style: ?*ffi.ZCssComputed = null;
        errdefer if (parent_style) |ps| ffi.zcss_computed_style_destroy(ps);

        var i = chain.items.len;
        while (i > 0) {
            i -= 1;
            const elem = chain.items[i];
            const inline_css = ffi.zhtml_node_get_attribute(elem, "style", 5).toSlice();
            const inline_ptr: ?[*]const u8 = if (inline_css.len == 0) null else inline_css.ptr;

            const computed = ffi.zcss_cascade_index_compute(
                idx,
                vt,
                elem,
                ctx,
                parent_style,
                inline_ptr,
                inline_css.len,
            ) orelse return error.OutOfMemory;

            if (parent_style) |ps| ffi.zcss_computed_style_destroy(ps);
            parent_style = computed;
        }

        return .{ .handle = parent_style.? };
    }
};

fn collectStyleTags(alloc: std.mem.Allocator, parent: *const Node, out: *std.ArrayList(u8), depth: usize) !void {
    if (depth > 512) return;
    var cur = ffi.zhtml_node_first_child(parent);
    while (cur) |ch| {
        if (ffi.zhtml_node_get_kind(ch) == 2) {
            const tag = ffi.zhtml_node_tag_name(ch).toSlice();
            if (std.ascii.eqlIgnoreCase(tag, "style")) {
                var ptr: ?[*]u8 = null;
                var len: usize = 0;
                if (ffi.zhtml_node_text_content(ch, &ptr, &len) == 0) {
                    defer ffi.zhtml_string_destroy(ptr, len);
                    if (ptr != null and len > 0) {
                        if (out.items.len > 0) try out.append(alloc, '\n');
                        try out.appendSlice(alloc, ptr.?[0..len]);
                    }
                }
            } else {
                try collectStyleTags(alloc, ch, out, depth + 1);
            }
        }
        cur = ffi.zhtml_node_next_sibling(ch);
    }
}
