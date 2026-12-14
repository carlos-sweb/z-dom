/*
 * z-dom — Pure-Zig WHATWG DOM Engine C-ABI v1
 * Composes precompiled libzhtml (v0.1.1+) + libzcss (v1.0.1+).
 * Zero C dependencies, zero-libc static builds.
 * License: MIT
 */

#ifndef ZDOM_H
#define ZDOM_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ZDOM_VERSION_MAJOR 0
#define ZDOM_VERSION_MINOR 1
#define ZDOM_VERSION_PATCH 0

typedef struct zdom_document zdom_document;
typedef struct zdom_node zdom_node;
typedef struct zdom_computed zdom_computed;

typedef struct zdom_str {
    const char *ptr;
    size_t len;
} zdom_str;

typedef enum zdom_status {
    ZDOM_OK = 0,
    ZDOM_ERR_NULL = 1,
    ZDOM_ERR_NOMEM = 2,
    ZDOM_ERR_INVALID_SELECTOR = 3,
    ZDOM_ERR_INVALID = 4
} zdom_status;

typedef struct zdom_media_env {
    const char *media_type;
    size_t media_type_len;
    double width_px;
    double height_px;
} zdom_media_env;

typedef struct zdom_event {
    const char *type_ptr;
    size_t type_len;
    zdom_node *target;
    zdom_node *current_target;
    uint8_t phase;              /* 0=none, 1=capturing, 2=at_target, 3=bubbling */
    uint8_t bubbles;
    uint8_t cancelable;
    uint8_t default_prevented;
    uint8_t propagation_stopped;
    uint8_t immediate_stopped;
} zdom_event;

typedef void (*zdom_event_cb)(zdom_event *event, void *user_ctx);

/* Version & ABI */
uint32_t zdom_abi_version(void);
const char *zdom_version(void);

/* Document lifecycle */
zdom_document *zdom_document_parse(const char *html, size_t len);
zdom_document *zdom_document_parse_fragment(const char *html, size_t len, const char *ctx_tag, size_t ctx_len);
void zdom_document_destroy(zdom_document *doc);

zdom_node *zdom_document_root(const zdom_document *doc);
zdom_node *zdom_document_html(const zdom_document *doc);
zdom_node *zdom_document_head(const zdom_document *doc);
zdom_node *zdom_document_body(const zdom_document *doc);
zdom_node *zdom_document_get_element_by_id(const zdom_document *doc, const char *id, size_t id_len);

/* Selectors API */
zdom_node *zdom_query_selector(zdom_node *root, const char *selector, size_t sel_len);
zdom_status zdom_query_selector_all(zdom_node *root, const char *selector, size_t sel_len, zdom_node ***out_nodes, size_t *out_len);
void zdom_node_list_destroy(zdom_node **nodes, size_t len);
int zdom_node_matches(const zdom_node *node, const char *selector, size_t sel_len);
zdom_node *zdom_node_closest(zdom_node *node, const char *selector, size_t sel_len);

/* Node creation, attributes, classList & mutation */
zdom_node *zdom_create_element(zdom_document *doc, const char *tag, size_t tag_len);
zdom_node *zdom_create_text(zdom_document *doc, const char *text, size_t text_len);
zdom_node *zdom_clone_node(zdom_document *doc, const zdom_node *node, int deep);
zdom_status zdom_append_child(zdom_document *doc, zdom_node *parent, zdom_node *child);
zdom_status zdom_insert_before(zdom_document *doc, zdom_node *parent, zdom_node *child, zdom_node *ref);
zdom_status zdom_remove_child(zdom_document *doc, zdom_node *parent, zdom_node *child);
zdom_status zdom_set_attribute(zdom_document *doc, zdom_node *node, const char *name, size_t name_len, const char *val, size_t val_len);
int zdom_remove_attribute(zdom_node *node, const char *name, size_t name_len);
zdom_str zdom_get_attribute(const zdom_node *node, const char *name, size_t name_len);
zdom_status zdom_set_text_content(zdom_document *doc, zdom_node *node, const char *text, size_t text_len);
zdom_status zdom_set_inner_html(zdom_document *doc, zdom_node *node, const char *html, size_t html_len);

int zdom_classlist_contains(const zdom_node *node, const char *cls, size_t cls_len);
zdom_status zdom_classlist_add(zdom_document *doc, zdom_node *node, const char *cls, size_t cls_len);
zdom_status zdom_classlist_remove(zdom_document *doc, zdom_node *node, const char *cls, size_t cls_len);
int zdom_classlist_toggle(zdom_document *doc, zdom_node *node, const char *cls, size_t cls_len);

/* Serialization (free returned string with zdom_string_destroy) */
zdom_status zdom_serialize_document(const zdom_document *doc, char **out_ptr, size_t *out_len);
zdom_status zdom_node_outer_html(const zdom_node *node, char **out_ptr, size_t *out_len);
zdom_status zdom_node_inner_html(const zdom_node *node, char **out_ptr, size_t *out_len);
zdom_status zdom_node_text_content(const zdom_node *node, char **out_ptr, size_t *out_len);
void zdom_string_destroy(char *ptr, size_t len);

/* Stylesheets & CSSOM getComputedStyle */
zdom_status zdom_document_add_stylesheet(zdom_document *doc, const char *css, size_t css_len);
zdom_computed *zdom_get_computed_style(zdom_document *doc, const zdom_node *node, const zdom_media_env *env);
void zdom_computed_destroy(zdom_computed *style);
zdom_status zdom_computed_get_color(const zdom_computed *style, const char *prop, size_t prop_len, float *r, float *g, float *b, float *a);
zdom_status zdom_computed_get_length_px(const zdom_computed *style, const char *prop, size_t prop_len, double *px);
zdom_status zdom_computed_get_raw(const zdom_computed *style, const char *prop, size_t prop_len, char **out_ptr, size_t *out_len);

/* WHATWG EventTarget (capture -> target -> bubble) */
zdom_status zdom_add_event_listener(zdom_document *doc, zdom_node *node, const char *type, size_t type_len, zdom_event_cb cb, void *user_ctx, int capture);
int zdom_remove_event_listener(zdom_document *doc, zdom_node *node, const char *type, size_t type_len, zdom_event_cb cb, int capture);
/* Returns 1 if not canceled (!default_prevented), 0 if canceled, -1 on error. */
int zdom_dispatch_event(zdom_document *doc, zdom_node *target, const char *type, size_t type_len, int bubbles, int cancelable);

#ifdef __cplusplus
}
#endif

#endif /* ZDOM_H */
