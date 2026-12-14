//! Writable CSSOM `CSSStyleDeclaration` (`element.style`) synchronized
//! bidirectionally with the element's `style="..."` attribute.

const std = @import("std");
const ffi = @import("ffi.zig");

pub const Node = ffi.ZHtmlNode;

const Decl = struct {
    prop: []const u8,
    val: []const u8,
    important: bool,
};

fn parseDecls(allocator: std.mem.Allocator, css: []const u8) !std.ArrayList(Decl) {
    var list: std.ArrayList(Decl) = .empty;
    errdefer list.deinit(allocator);

    var it = std.mem.splitScalar(u8, css, ';');
    while (it.next()) |raw| {
        const entry = std.mem.trim(u8, raw, " \t\r\n");
        if (entry.len == 0) continue;
        const colon = std.mem.indexOfScalar(u8, entry, ':') orelse continue;
        const prop = std.mem.trim(u8, entry[0..colon], " \t\r\n");
        if (prop.len == 0) continue;
        var val = std.mem.trim(u8, entry[colon + 1 ..], " \t\r\n");
        var important = false;
        if (val.len >= 10) {
            const tail = val[val.len - 10 ..];
            if (std.ascii.eqlIgnoreCase(tail, "!important")) {
                important = true;
                val = std.mem.trim(u8, val[0 .. val.len - 10], " \t\r\n");
            }
        }
        // Deduplicate: later declaration overrides earlier one
        var replaced = false;
        for (list.items) |*d| {
            if (std.ascii.eqlIgnoreCase(d.prop, prop)) {
                d.val = val;
                d.important = important;
                replaced = true;
                break;
            }
        }
        if (!replaced) {
            try list.append(allocator, .{ .prop = prop, .val = val, .important = important });
        }
    }
    return list;
}

fn serializeDecls(allocator: std.mem.Allocator, decls: []const Decl) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    for (decls, 0..) |d, i| {
        if (i > 0) try out.append(allocator, ' ');
        try out.appendSlice(allocator, d.prop);
        try out.appendSlice(allocator, ": ");
        try out.appendSlice(allocator, d.val);
        if (d.important) try out.appendSlice(allocator, " !important");
        try out.append(allocator, ';');
    }
    return out.toOwnedSlice(allocator);
}

/// Returns the inline `style` value for `prop` (empty string if absent). Caller frees.
pub fn getPropertyValue(allocator: std.mem.Allocator, node: *const Node, prop: []const u8) ![]u8 {
    const css = ffi.zhtml_node_get_attribute(node, "style", 5).toSlice();
    if (css.len == 0 or prop.len == 0) return allocator.dupe(u8, "");
    var decls = try parseDecls(allocator, css);
    defer decls.deinit(allocator);
    for (decls.items) |d| {
        if (std.ascii.eqlIgnoreCase(d.prop, prop)) {
            return allocator.dupe(u8, d.val);
        }
    }
    return allocator.dupe(u8, "");
}

/// Returns `"important"` if `prop` is declared `!important` inline, else `""`.
pub fn getPropertyPriority(allocator: std.mem.Allocator, node: *const Node, prop: []const u8) ![]const u8 {
    const css = ffi.zhtml_node_get_attribute(node, "style", 5).toSlice();
    if (css.len == 0 or prop.len == 0) return "";
    var decls = try parseDecls(allocator, css);
    defer decls.deinit(allocator);
    for (decls.items) |d| {
        if (std.ascii.eqlIgnoreCase(d.prop, prop)) {
            return if (d.important) "important" else "";
        }
    }
    return "";
}

/// Computes the new serialized `style="..."` string after setting `prop: value [!important]`.
/// Caller writes it back with `doc.setAttribute(node, "style", res)` and frees `res`.
pub fn buildSetProperty(
    allocator: std.mem.Allocator,
    node: *const Node,
    prop: []const u8,
    value: []const u8,
    important: bool,
) ![]u8 {
    const css = ffi.zhtml_node_get_attribute(node, "style", 5).toSlice();
    var decls = try parseDecls(allocator, css);
    defer decls.deinit(allocator);

    const trimmed_val = std.mem.trim(u8, value, " \t\r\n");
    if (trimmed_val.len == 0) {
        // Setting empty value removes the property per CSSOM §6.7.2
        for (decls.items, 0..) |d, idx| {
            if (std.ascii.eqlIgnoreCase(d.prop, prop)) {
                _ = decls.orderedRemove(idx);
                break;
            }
        }
        return serializeDecls(allocator, decls.items);
    }

    var updated = false;
    for (decls.items) |*d| {
        if (std.ascii.eqlIgnoreCase(d.prop, prop)) {
            d.val = trimmed_val;
            d.important = important;
            updated = true;
            break;
        }
    }
    if (!updated) {
        try decls.append(allocator, .{ .prop = prop, .val = trimmed_val, .important = important });
    }
    return serializeDecls(allocator, decls.items);
}

/// Computes the new serialized `style="..."` string after removing `prop`.
pub fn buildRemoveProperty(
    allocator: std.mem.Allocator,
    node: *const Node,
    prop: []const u8,
) !struct { new_css: []u8, removed: bool } {
    const css = ffi.zhtml_node_get_attribute(node, "style", 5).toSlice();
    var decls = try parseDecls(allocator, css);
    defer decls.deinit(allocator);

    var removed = false;
    for (decls.items, 0..) |d, idx| {
        if (std.ascii.eqlIgnoreCase(d.prop, prop)) {
            _ = decls.orderedRemove(idx);
            removed = true;
            break;
        }
    }
    return .{
        .new_css = try serializeDecls(allocator, decls.items),
        .removed = removed,
    };
}
