//! Zero-libc C-ABI bindings to precompiled `libzhtml` (v0.1.1+) and `libzcss` (v1.0.1+).
//! Uses `extern fn` (without `"c"`) so static builds require zero libc.

const std = @import("std");

pub const ZHtmlDocument = opaque {};
pub const ZHtmlNode = opaque {};
pub const ZHtmlDomVTable = opaque {};

pub const ZCssSelector = opaque {};
pub const ZCssCssom = opaque {};
pub const ZCssCascadeIndex = opaque {};
pub const ZCssComputed = opaque {};

pub const CStr = extern struct {
    ptr: [*]const u8,
    len: usize,

    pub fn toSlice(self: CStr) []const u8 {
        if (self.len == 0) return "";
        return self.ptr[0..self.len];
    }
};

pub const ZCssMediaEnv = extern struct {
    media_type: ?[*]const u8 = null,
    media_type_len: usize = 0,
    width_px: f64 = 1280.0,
    height_px: f64 = 720.0,
};

// --- libzhtml v0.1.1+ ---
pub extern fn zhtml_abi_version() callconv(.c) u32;
pub extern fn zhtml_parse_document(html: ?[*]const u8, len: usize) callconv(.c) ?*ZHtmlDocument;
pub extern fn zhtml_parse_fragment(html: ?[*]const u8, len: usize, ctx: ?[*]const u8, ctx_len: usize) callconv(.c) ?*ZHtmlDocument;
pub extern fn zhtml_document_destroy(doc: ?*ZHtmlDocument) callconv(.c) void;

pub extern fn zhtml_document_root(doc: ?*const ZHtmlDocument) callconv(.c) ?*ZHtmlNode;
pub extern fn zhtml_document_html(doc: ?*const ZHtmlDocument) callconv(.c) ?*ZHtmlNode;
pub extern fn zhtml_document_head(doc: ?*const ZHtmlDocument) callconv(.c) ?*ZHtmlNode;
pub extern fn zhtml_document_body(doc: ?*const ZHtmlDocument) callconv(.c) ?*ZHtmlNode;
pub extern fn zhtml_document_quirks_mode(doc: ?*const ZHtmlDocument) callconv(.c) c_int;
pub extern fn zhtml_document_get_element_by_id(doc: ?*const ZHtmlDocument, id: ?[*]const u8, id_len: usize) callconv(.c) ?*ZHtmlNode;

pub extern fn zhtml_node_get_kind(node: ?*const ZHtmlNode) callconv(.c) c_int;
pub extern fn zhtml_node_get_namespace(node: ?*const ZHtmlNode) callconv(.c) c_int;
pub extern fn zhtml_node_tag_name(node: ?*const ZHtmlNode) callconv(.c) CStr;
pub extern fn zhtml_node_data(node: ?*const ZHtmlNode) callconv(.c) CStr;
pub extern fn zhtml_node_get_attribute(node: ?*const ZHtmlNode, name: ?[*]const u8, name_len: usize) callconv(.c) CStr;
pub extern fn zhtml_node_has_class(node: ?*const ZHtmlNode, cls: ?[*]const u8, cls_len: usize) callconv(.c) c_int;
pub extern fn zhtml_node_attr_count(node: ?*const ZHtmlNode) callconv(.c) usize;

pub extern fn zhtml_node_parent(node: ?*const ZHtmlNode) callconv(.c) ?*ZHtmlNode;
pub extern fn zhtml_node_first_child(node: ?*const ZHtmlNode) callconv(.c) ?*ZHtmlNode;
pub extern fn zhtml_node_last_child(node: ?*const ZHtmlNode) callconv(.c) ?*ZHtmlNode;
pub extern fn zhtml_node_prev_sibling(node: ?*const ZHtmlNode) callconv(.c) ?*ZHtmlNode;
pub extern fn zhtml_node_next_sibling(node: ?*const ZHtmlNode) callconv(.c) ?*ZHtmlNode;
pub extern fn zhtml_node_template_content(node: ?*const ZHtmlNode) callconv(.c) ?*ZHtmlNode;

pub extern fn zhtml_serialize_document(doc: ?*const ZHtmlDocument, out_ptr: *?[*]u8, out_len: *usize) callconv(.c) c_int;
pub extern fn zhtml_node_outer_html(node: ?*const ZHtmlNode, out_ptr: *?[*]u8, out_len: *usize) callconv(.c) c_int;
pub extern fn zhtml_node_inner_html(node: ?*const ZHtmlNode, out_ptr: *?[*]u8, out_len: *usize) callconv(.c) c_int;
pub extern fn zhtml_node_text_content(node: ?*const ZHtmlNode, out_ptr: *?[*]u8, out_len: *usize) callconv(.c) c_int;
pub extern fn zhtml_string_destroy(ptr: ?[*]u8, len: usize) callconv(.c) void;

pub extern fn zhtml_get_dom_vtable() callconv(.c) *const ZHtmlDomVTable;

// DOM Mutation (z-html v0.1.1+)
pub extern fn zhtml_document_create_element(doc: ?*ZHtmlDocument, tag: ?[*]const u8, tag_len: usize, ns: c_int) callconv(.c) ?*ZHtmlNode;
pub extern fn zhtml_document_create_text(doc: ?*ZHtmlDocument, text: ?[*]const u8, text_len: usize) callconv(.c) ?*ZHtmlNode;
pub extern fn zhtml_document_create_comment(doc: ?*ZHtmlDocument, text: ?[*]const u8, text_len: usize) callconv(.c) ?*ZHtmlNode;
pub extern fn zhtml_document_clone_node(doc: ?*ZHtmlDocument, node: ?*const ZHtmlNode, deep: c_int) callconv(.c) ?*ZHtmlNode;
pub extern fn zhtml_node_append_child(parent: ?*ZHtmlNode, child: ?*ZHtmlNode) callconv(.c) c_int;
pub extern fn zhtml_node_insert_before(parent: ?*ZHtmlNode, child: ?*ZHtmlNode, ref: ?*ZHtmlNode) callconv(.c) c_int;
pub extern fn zhtml_node_remove_child(parent: ?*ZHtmlNode, child: ?*ZHtmlNode) callconv(.c) c_int;
pub extern fn zhtml_node_set_attribute(doc: ?*ZHtmlDocument, node: ?*ZHtmlNode, name: ?[*]const u8, name_len: usize, val: ?[*]const u8, val_len: usize) callconv(.c) c_int;
pub extern fn zhtml_node_remove_attribute(node: ?*ZHtmlNode, name: ?[*]const u8, name_len: usize) callconv(.c) c_int;
pub extern fn zhtml_node_set_text_content(doc: ?*ZHtmlDocument, node: ?*ZHtmlNode, text: ?[*]const u8, text_len: usize) callconv(.c) c_int;
pub extern fn zhtml_node_set_inner_html(doc: ?*ZHtmlDocument, node: ?*ZHtmlNode, html: ?[*]const u8, html_len: usize) callconv(.c) c_int;

// --- libzcss v1.0.1+ ---
pub extern fn zcss_abi_version() callconv(.c) u32;
pub extern fn zcss_selector_parse(css: ?[*]const u8, len: usize) callconv(.c) ?*ZCssSelector;
pub extern fn zcss_selector_destroy(sel: ?*ZCssSelector) callconv(.c) void;
pub extern fn zcss_selector_matches(sel: ?*const ZCssSelector, vt: *const ZHtmlDomVTable, node: *const ZHtmlNode, ctx: ?*anyopaque) callconv(.c) c_int;

pub extern fn zcss_cssom_parse(css: ?[*]const u8, len: usize) callconv(.c) ?*ZCssCssom;
pub extern fn zcss_cssom_destroy(om: ?*ZCssCssom) callconv(.c) void;
pub extern fn zcss_cascade_index_create(om: ?*const ZCssCssom, env: ?*const ZCssMediaEnv) callconv(.c) ?*ZCssCascadeIndex;
pub extern fn zcss_cascade_index_destroy(index: ?*ZCssCascadeIndex) callconv(.c) void;
pub extern fn zcss_cascade_index_compute(
    index: ?*ZCssCascadeIndex,
    vt: *const ZHtmlDomVTable,
    node: *const ZHtmlNode,
    ctx: ?*anyopaque,
    parent: ?*const ZCssComputed,
    inline_css: ?[*]const u8,
    inline_len: usize,
) callconv(.c) ?*ZCssComputed;
pub extern fn zcss_computed_style_destroy(style: ?*ZCssComputed) callconv(.c) void;
pub extern fn zcss_computed_get_color(style: ?*const ZCssComputed, name: ?[*]const u8, name_len: usize, r: *f32, g: *f32, b: *f32, a: *f32) callconv(.c) c_int;
pub extern fn zcss_computed_get_length_px(style: ?*const ZCssComputed, name: ?[*]const u8, name_len: usize, px: *f64) callconv(.c) c_int;
pub extern fn zcss_computed_get_raw(style: ?*const ZCssComputed, name: ?[*]const u8, name_len: usize, out_ptr: *?[*]u8, out_len: *usize) callconv(.c) c_int;
pub extern fn zcss_string_destroy(ptr: ?[*]u8, len: usize) callconv(.c) void;
