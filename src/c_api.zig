//! Stable C-ABI v1 export surface for `z-dom` (`libzdom.{a,lib,so,dll}`).
//! Uses `std.heap.smp_allocator` (zero-libc static builds).

const std = @import("std");
const zdom = @import("root.zig");

const gpa = std.heap.smp_allocator;

const CStr = zdom.ffi.CStr;
const Node = zdom.Node;

const DocHandle = struct {
    doc: zdom.Document,
};

const ComputedHandle = struct {
    style: zdom.ComputedStyle,
};

pub const CMediaEnv = extern struct {
    media_type: ?[*]const u8 = null,
    media_type_len: usize = 0,
    width_px: f64 = 1280.0,
    height_px: f64 = 720.0,
};

export fn zdom_abi_version() callconv(.c) u32 {
    return zdom.abi_version;
}

export fn zdom_version() callconv(.c) [*:0]const u8 {
    return zdom.version;
}

export fn zdom_document_parse(html: ?[*]const u8, len: usize) callconv(.c) ?*DocHandle {
    const src: []const u8 = if (html) |p| p[0..len] else &.{};
    const doc = zdom.Document.parse(gpa, src) catch return null;
    const h = gpa.create(DocHandle) catch {
        var tmp = doc;
        tmp.deinit();
        return null;
    };
    h.* = .{ .doc = doc };
    return h;
}

export fn zdom_document_parse_fragment(
    html: ?[*]const u8,
    len: usize,
    ctx_tag: ?[*]const u8,
    ctx_len: usize,
) callconv(.c) ?*DocHandle {
    const src: []const u8 = if (html) |p| p[0..len] else &.{};
    const ctx: []const u8 = if (ctx_tag) |p| p[0..ctx_len] else "div";
    const doc = zdom.Document.parseFragment(gpa, src, ctx) catch return null;
    const h = gpa.create(DocHandle) catch {
        var tmp = doc;
        tmp.deinit();
        return null;
    };
    h.* = .{ .doc = doc };
    return h;
}

export fn zdom_document_destroy(doc: ?*DocHandle) callconv(.c) void {
    const h = doc orelse return;
    h.doc.deinit();
    gpa.destroy(h);
}

export fn zdom_document_root(doc: ?*const DocHandle) callconv(.c) ?*Node {
    const h = doc orelse return null;
    return h.doc.root();
}

export fn zdom_document_html(doc: ?*const DocHandle) callconv(.c) ?*Node {
    const h = doc orelse return null;
    return h.doc.htmlElement();
}

export fn zdom_document_head(doc: ?*const DocHandle) callconv(.c) ?*Node {
    const h = doc orelse return null;
    return h.doc.head();
}

export fn zdom_document_body(doc: ?*const DocHandle) callconv(.c) ?*Node {
    const h = doc orelse return null;
    return h.doc.body();
}

export fn zdom_document_get_element_by_id(doc: ?*const DocHandle, id: ?[*]const u8, id_len: usize) callconv(.c) ?*Node {
    const h = doc orelse return null;
    const p = id orelse return null;
    return h.doc.getElementById(p[0..id_len]);
}

// --- Selectors API ---
export fn zdom_query_selector(root: ?*Node, sel: ?[*]const u8, sel_len: usize) callconv(.c) ?*Node {
    const r = root orelse return null;
    const s = sel orelse return null;
    return zdom.Document.querySelectorFrom(r, s[0..sel_len]) catch null;
}

export fn zdom_query_selector_all(
    root: ?*Node,
    sel: ?[*]const u8,
    sel_len: usize,
    out_nodes: ?*?[*]*Node,
    out_len: ?*usize,
) callconv(.c) c_int {
    const r = root orelse return 1;
    const s = sel orelse return 1;
    const p_slot = out_nodes orelse return 1;
    const l_slot = out_len orelse return 1;
    const list = zdom.Document.querySelectorAllFrom(gpa, r, s[0..sel_len]) catch |err| return switch (err) {
        error.InvalidSelector => 3,
        error.OutOfMemory => 2,
    };
    p_slot.* = if (list.len == 0) null else list.ptr;
    l_slot.* = list.len;
    return 0;
}

export fn zdom_node_list_destroy(nodes: ?[*]*Node, len: usize) callconv(.c) void {
    const p = nodes orelse return;
    if (len == 0) return;
    gpa.free(p[0..len]);
}

export fn zdom_node_matches(node: ?*const Node, sel: ?[*]const u8, sel_len: usize) callconv(.c) c_int {
    const n = node orelse return 0;
    const s = sel orelse return 0;
    const ok = zdom.Document.matches(n, s[0..sel_len]) catch return 0;
    return if (ok) 1 else 0;
}

export fn zdom_node_closest(node: ?*Node, sel: ?[*]const u8, sel_len: usize) callconv(.c) ?*Node {
    const n = node orelse return null;
    const s = sel orelse return null;
    return zdom.Document.closest(n, s[0..sel_len]) catch null;
}

// --- Mutation & classList ---
export fn zdom_create_element(doc: ?*DocHandle, tag: ?[*]const u8, tag_len: usize) callconv(.c) ?*Node {
    const h = doc orelse return null;
    const t = tag orelse return null;
    return h.doc.createElement(t[0..tag_len]) catch null;
}

export fn zdom_create_text(doc: ?*DocHandle, text: ?[*]const u8, text_len: usize) callconv(.c) ?*Node {
    const h = doc orelse return null;
    const s: []const u8 = if (text) |p| p[0..text_len] else "";
    return h.doc.createTextNode(s) catch null;
}

export fn zdom_clone_node(doc: ?*DocHandle, node: ?*const Node, deep: c_int) callconv(.c) ?*Node {
    const h = doc orelse return null;
    const n = node orelse return null;
    return h.doc.cloneNode(n, deep != 0) catch null;
}

export fn zdom_append_child(doc: ?*DocHandle, parent: ?*Node, child: ?*Node) callconv(.c) c_int {
    const h = doc orelse return 1;
    const p = parent orelse return 1;
    const c = child orelse return 1;
    h.doc.appendChild(p, c);
    return 0;
}

export fn zdom_insert_before(doc: ?*DocHandle, parent: ?*Node, child: ?*Node, ref: ?*Node) callconv(.c) c_int {
    const h = doc orelse return 1;
    const p = parent orelse return 1;
    const c = child orelse return 1;
    h.doc.insertBefore(p, c, ref);
    return 0;
}

export fn zdom_remove_child(doc: ?*DocHandle, parent: ?*Node, child: ?*Node) callconv(.c) c_int {
    const h = doc orelse return 1;
    const p = parent orelse return 1;
    const c = child orelse return 1;
    h.doc.removeChild(p, c);
    return 0;
}

export fn zdom_set_attribute(
    doc: ?*DocHandle,
    node: ?*Node,
    name: ?[*]const u8,
    name_len: usize,
    val: ?[*]const u8,
    val_len: usize,
) callconv(.c) c_int {
    const h = doc orelse return 1;
    const n = node orelse return 1;
    const np = name orelse return 1;
    const v: []const u8 = if (val) |vp| vp[0..val_len] else "";
    h.doc.setAttribute(n, np[0..name_len], v) catch return 2;
    return 0;
}

export fn zdom_remove_attribute(node: ?*Node, name: ?[*]const u8, name_len: usize) callconv(.c) c_int {
    const n = node orelse return 0;
    const np = name orelse return 0;
    return if (zdom.Document.removeAttribute(n, np[0..name_len])) 1 else 0;
}

export fn zdom_get_attribute(node: ?*const Node, name: ?[*]const u8, name_len: usize) callconv(.c) CStr {
    const n = node orelse return .{ .ptr = "", .len = 0 };
    const np = name orelse return .{ .ptr = "", .len = 0 };
    const s = zdom.Document.getAttribute(n, np[0..name_len]);
    return .{ .ptr = if (s.len == 0) "" else s.ptr, .len = s.len };
}

export fn zdom_set_text_content(doc: ?*DocHandle, node: ?*Node, text: ?[*]const u8, text_len: usize) callconv(.c) c_int {
    const h = doc orelse return 1;
    const n = node orelse return 1;
    const t: []const u8 = if (text) |p| p[0..text_len] else "";
    h.doc.setTextContent(n, t) catch return 2;
    return 0;
}

export fn zdom_set_inner_html(doc: ?*DocHandle, node: ?*Node, html: ?[*]const u8, html_len: usize) callconv(.c) c_int {
    const h = doc orelse return 1;
    const n = node orelse return 1;
    const s: []const u8 = if (html) |p| p[0..html_len] else "";
    h.doc.setInnerHtml(n, s) catch return 2;
    return 0;
}

export fn zdom_classlist_contains(node: ?*const Node, cls: ?[*]const u8, cls_len: usize) callconv(.c) c_int {
    const n = node orelse return 0;
    const c = cls orelse return 0;
    return if (zdom.Document.classListContains(n, c[0..cls_len])) 1 else 0;
}

export fn zdom_classlist_add(doc: ?*DocHandle, node: ?*Node, cls: ?[*]const u8, cls_len: usize) callconv(.c) c_int {
    const h = doc orelse return 1;
    const n = node orelse return 1;
    const c = cls orelse return 1;
    h.doc.classListAdd(n, c[0..cls_len]) catch return 2;
    return 0;
}

export fn zdom_classlist_remove(doc: ?*DocHandle, node: ?*Node, cls: ?[*]const u8, cls_len: usize) callconv(.c) c_int {
    const h = doc orelse return 1;
    const n = node orelse return 1;
    const c = cls orelse return 1;
    h.doc.classListRemove(n, c[0..cls_len]) catch return 2;
    return 0;
}

export fn zdom_classlist_toggle(doc: ?*DocHandle, node: ?*Node, cls: ?[*]const u8, cls_len: usize) callconv(.c) c_int {
    const h = doc orelse return -1;
    const n = node orelse return -1;
    const c = cls orelse return -1;
    const added = h.doc.classListToggle(n, c[0..cls_len]) catch return -1;
    return if (added) 1 else 0;
}

// --- Serialization ---
export fn zdom_serialize_document(doc: ?*const DocHandle, out_ptr: ?*?[*]u8, out_len: ?*usize) callconv(.c) c_int {
    const h = doc orelse return 1;
    const p_slot = out_ptr orelse return 1;
    const l_slot = out_len orelse return 1;
    const s = h.doc.serialize(gpa) catch return 2;
    p_slot.* = if (s.len == 0) null else s.ptr;
    l_slot.* = s.len;
    return 0;
}

export fn zdom_node_outer_html(node: ?*const Node, out_ptr: ?*?[*]u8, out_len: ?*usize) callconv(.c) c_int {
    const n = node orelse return 1;
    const p_slot = out_ptr orelse return 1;
    const l_slot = out_len orelse return 1;
    const s = zdom.Document.outerHtml(gpa, n) catch return 2;
    p_slot.* = if (s.len == 0) null else s.ptr;
    l_slot.* = s.len;
    return 0;
}

export fn zdom_node_inner_html(node: ?*const Node, out_ptr: ?*?[*]u8, out_len: ?*usize) callconv(.c) c_int {
    const n = node orelse return 1;
    const p_slot = out_ptr orelse return 1;
    const l_slot = out_len orelse return 1;
    const s = zdom.Document.innerHtml(gpa, n) catch return 2;
    p_slot.* = if (s.len == 0) null else s.ptr;
    l_slot.* = s.len;
    return 0;
}

export fn zdom_node_text_content(node: ?*const Node, out_ptr: ?*?[*]u8, out_len: ?*usize) callconv(.c) c_int {
    const n = node orelse return 1;
    const p_slot = out_ptr orelse return 1;
    const l_slot = out_len orelse return 1;
    const s = zdom.Document.textContent(gpa, n) catch return 2;
    p_slot.* = if (s.len == 0) null else s.ptr;
    l_slot.* = s.len;
    return 0;
}

export fn zdom_string_destroy(ptr: ?[*]u8, len: usize) callconv(.c) void {
    const p = ptr orelse return;
    if (len == 0) return;
    gpa.free(p[0..len]);
}

// --- Stylesheets & getComputedStyle ---
export fn zdom_document_add_stylesheet(doc: ?*DocHandle, css: ?[*]const u8, css_len: usize) callconv(.c) c_int {
    const h = doc orelse return 1;
    const s: []const u8 = if (css) |p| p[0..css_len] else "";
    h.doc.addStylesheet(s) catch return 2;
    return 0;
}

export fn zdom_get_computed_style(doc: ?*DocHandle, node: ?*const Node, env_ptr: ?*const CMediaEnv) callconv(.c) ?*ComputedHandle {
    const h = doc orelse return null;
    const n = node orelse return null;
    var env: zdom.MediaEnv = .{};
    if (env_ptr) |e| {
        if (e.media_type != null and e.media_type_len > 0) {
            env.media_type = e.media_type.?[0..e.media_type_len];
        }
        if (e.width_px > 0) env.width_px = e.width_px;
        if (e.height_px > 0) env.height_px = e.height_px;
    }
    const cs = h.doc.getComputedStyle(n, env) catch return null;
    const wrapped = gpa.create(ComputedHandle) catch {
        var tmp = cs;
        tmp.deinit();
        return null;
    };
    wrapped.* = .{ .style = cs };
    return wrapped;
}

export fn zdom_computed_destroy(style: ?*ComputedHandle) callconv(.c) void {
    const h = style orelse return;
    h.style.deinit();
    gpa.destroy(h);
}

export fn zdom_computed_get_color(
    style: ?*const ComputedHandle,
    prop: ?[*]const u8,
    prop_len: usize,
    r: ?*f32,
    g: ?*f32,
    b: ?*f32,
    a: ?*f32,
) callconv(.c) c_int {
    const h = style orelse return 1;
    const p = prop orelse return 1;
    const col = h.style.getColor(p[0..prop_len]) orelse return 4;
    if (r) |rp| rp.* = col.r;
    if (g) |gp| gp.* = col.g;
    if (b) |bp| bp.* = col.b;
    if (a) |ap| ap.* = col.a;
    return 0;
}

export fn zdom_computed_get_length_px(
    style: ?*const ComputedHandle,
    prop: ?[*]const u8,
    prop_len: usize,
    px: ?*f64,
) callconv(.c) c_int {
    const h = style orelse return 1;
    const p = prop orelse return 1;
    const v = h.style.getLengthPx(p[0..prop_len]) orelse return 4;
    if (px) |slot| slot.* = v;
    return 0;
}

export fn zdom_computed_get_raw(
    style: ?*const ComputedHandle,
    prop: ?[*]const u8,
    prop_len: usize,
    out_ptr: ?*?[*]u8,
    out_len: ?*usize,
) callconv(.c) c_int {
    const h = style orelse return 1;
    const p = prop orelse return 1;
    const p_slot = out_ptr orelse return 1;
    const l_slot = out_len orelse return 1;
    const s = (h.style.getRaw(gpa, p[0..prop_len]) catch return 2) orelse return 4;
    p_slot.* = if (s.len == 0) null else s.ptr;
    l_slot.* = s.len;
    return 0;
}

// --- EventTarget ---
export fn zdom_add_event_listener(
    doc: ?*DocHandle,
    node: ?*Node,
    type_ptr: ?[*]const u8,
    type_len: usize,
    cb: ?zdom.EventCallback,
    user_ctx: ?*anyopaque,
    capture: c_int,
) callconv(.c) c_int {
    const h = doc orelse return 1;
    const n = node orelse return 1;
    const tp = type_ptr orelse return 1;
    const fn_cb = cb orelse return 1;
    h.doc.addEventListener(n, tp[0..type_len], fn_cb, user_ctx, capture != 0) catch return 2;
    return 0;
}

export fn zdom_remove_event_listener(
    doc: ?*DocHandle,
    node: ?*Node,
    type_ptr: ?[*]const u8,
    type_len: usize,
    cb: ?zdom.EventCallback,
    capture: c_int,
) callconv(.c) c_int {
    const h = doc orelse return 0;
    const n = node orelse return 0;
    const tp = type_ptr orelse return 0;
    const fn_cb = cb orelse return 0;
    return if (h.doc.removeEventListener(n, tp[0..type_len], fn_cb, capture != 0)) 1 else 0;
}

export fn zdom_dispatch_event(
    doc: ?*DocHandle,
    target: ?*Node,
    type_ptr: ?[*]const u8,
    type_len: usize,
    bubbles: c_int,
    cancelable: c_int,
) callconv(.c) c_int {
    const h = doc orelse return -1;
    const t = target orelse return -1;
    const tp = type_ptr orelse return -1;
    var ev = zdom.Event{
        .type_ptr = tp,
        .type_len = type_len,
        .bubbles = bubbles != 0,
        .cancelable = cancelable != 0,
    };
    const not_canceled = h.doc.dispatchEvent(t, &ev) catch return -1;
    return if (not_canceled) 1 else 0;
}
