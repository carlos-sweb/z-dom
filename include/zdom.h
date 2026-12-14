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
typedef struct zdom_abort_signal zdom_abort_signal;
typedef struct zdom_range zdom_range;

typedef struct zdom_str {
    const char *ptr;
    size_t len;
} zdom_str;

typedef enum zdom_status {
    ZDOM_OK = 0,
    ZDOM_ERR_NULL = 1,
    ZDOM_ERR_NOMEM = 2,
    ZDOM_ERR_INVALID_SELECTOR = 3,
    ZDOM_ERR_INVALID = 4,
    ZDOM_ERR_HIERARCHY = 5
} zdom_status;

typedef enum zdom_insert_position {
    ZDOM_POS_BEFOREBEGIN = 0,
    ZDOM_POS_AFTERBEGIN = 1,
    ZDOM_POS_BEFOREEND = 2,
    ZDOM_POS_AFTEREND = 3
} zdom_insert_position;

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
    uint8_t in_passive_listener;
    uint8_t is_trusted;
    uint8_t composed;
    double time_stamp;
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
zdom_node *zdom_document_window(const zdom_document *doc);
uint8_t zdom_document_get_ready_state(const zdom_document *doc);
zdom_status zdom_document_set_ready_state(zdom_document *doc, uint8_t state);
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
zdom_node *zdom_create_element_ns(zdom_document *doc, const char *tag, size_t tag_len, int ns);
zdom_node *zdom_create_text(zdom_document *doc, const char *text, size_t text_len);
zdom_node *zdom_create_comment(zdom_document *doc, const char *text, size_t text_len);
zdom_node *zdom_create_document_fragment(zdom_document *doc);
int zdom_node_is_document_fragment(const zdom_document *doc, const zdom_node *node);
zdom_node *zdom_clone_node(zdom_document *doc, const zdom_node *node, int deep);
zdom_status zdom_append_child(zdom_document *doc, zdom_node *parent, zdom_node *child);
zdom_status zdom_insert_before(zdom_document *doc, zdom_node *parent, zdom_node *child, zdom_node *ref);
zdom_status zdom_remove_child(zdom_document *doc, zdom_node *parent, zdom_node *child);
zdom_status zdom_replace_child(zdom_document *doc, zdom_node *parent, zdom_node *new_child, zdom_node *old_child);
zdom_status zdom_insert_adjacent_html(zdom_document *doc, zdom_node *node, zdom_insert_position pos, const char *html, size_t html_len);
zdom_status zdom_node_normalize(zdom_document *doc, zdom_node *node);
int zdom_node_contains(const zdom_node *ancestor, const zdom_node *descendant);
int zdom_node_is_connected(const zdom_document *doc, const zdom_node *node);
uint16_t zdom_node_compare_document_position(const zdom_document *doc, const zdom_node *a, const zdom_node *b);
zdom_status zdom_get_elements_by_tag_name(zdom_node *root, const char *tag, size_t tag_len, zdom_node ***out_nodes, size_t *out_len);
zdom_status zdom_get_elements_by_class_name(zdom_node *root, const char *classes, size_t classes_len, zdom_node ***out_nodes, size_t *out_len);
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

/* WHATWG EventTarget (capture -> target -> bubble, once/passive/AbortSignal) */
zdom_abort_signal *zdom_abort_signal_create(void);
void zdom_abort_signal_abort(zdom_abort_signal *sig);
int zdom_abort_signal_is_aborted(const zdom_abort_signal *sig);
void zdom_abort_signal_destroy(zdom_abort_signal *sig);

zdom_status zdom_add_event_listener(zdom_document *doc, zdom_node *node, const char *type, size_t type_len, zdom_event_cb cb, void *user_ctx, int capture);
zdom_status zdom_add_event_listener_ex(zdom_document *doc, zdom_node *node, const char *type, size_t type_len, zdom_event_cb cb, void *user_ctx, int capture, int once, int passive, const zdom_abort_signal *signal);
int zdom_remove_event_listener(zdom_document *doc, zdom_node *node, const char *type, size_t type_len, zdom_event_cb cb, int capture);
/* Returns 1 if not canceled (!default_prevented), 0 if canceled, -1 on error. */
int zdom_dispatch_event(zdom_document *doc, zdom_node *target, const char *type, size_t type_len, int bubbles, int cancelable);

/* MutationObserver (WHATWG DOM §4.3) */
typedef void (*zdom_mutation_cb)(uint32_t obs_id, size_t record_count, void *user_ctx);
uint32_t zdom_observer_create(zdom_document *doc, zdom_mutation_cb cb, void *user_ctx);
zdom_status zdom_observer_observe(zdom_document *doc, uint32_t obs_id, zdom_node *target, int child_list, int attributes, int character_data, int subtree, int attr_old, int char_old);
void zdom_observer_disconnect(zdom_document *doc, uint32_t obs_id);
size_t zdom_observer_pending_count(zdom_document *doc, uint32_t obs_id);
void zdom_observer_flush(zdom_document *doc);
void zdom_observer_destroy(zdom_document *doc, uint32_t obs_id);

/* Dynamic Element States (:hover, :focus, :checked, :disabled, etc.) & Forms */
#define ZDOM_STATE_HOVER        (1u << 0)
#define ZDOM_STATE_FOCUS        (1u << 1)
#define ZDOM_STATE_ACTIVE       (1u << 2)
#define ZDOM_STATE_CHECKED      (1u << 3)
#define ZDOM_STATE_DISABLED     (1u << 4)
#define ZDOM_STATE_VISITED      (1u << 5)
#define ZDOM_STATE_LINK         (1u << 6)
#define ZDOM_STATE_TARGET       (1u << 7)
#define ZDOM_STATE_FOCUS_WITHIN (1u << 8)
#define ZDOM_STATE_READ_ONLY    (1u << 9)
#define ZDOM_STATE_REQUIRED     (1u << 10)
#define ZDOM_STATE_VALID        (1u << 11)
#define ZDOM_STATE_INVALID      (1u << 12)

zdom_status zdom_node_set_state(zdom_document *doc, const zdom_node *node, uint16_t mask, int enabled);
int zdom_node_has_state(const zdom_document *doc, const zdom_node *node, uint16_t mask);
zdom_status zdom_document_set_focus(zdom_document *doc, zdom_node *node);
zdom_node *zdom_document_active_element(const zdom_document *doc);

/* Writable CSSStyleDeclaration (element.style) */
zdom_status zdom_style_set_property(zdom_document *doc, zdom_node *node, const char *prop, size_t prop_len, const char *val, size_t val_len, int important);
int zdom_style_remove_property(zdom_document *doc, zdom_node *node, const char *prop, size_t prop_len);
zdom_status zdom_style_get_property(const zdom_node *node, const char *prop, size_t prop_len, char **out_ptr, size_t *out_len);

/* Form control state */
zdom_status zdom_form_set_value(zdom_document *doc, const zdom_node *node, const char *val, size_t val_len);
zdom_str zdom_form_get_value(const zdom_document *doc, const zdom_node *node);
void zdom_form_reset(zdom_document *doc, const zdom_node *form_node);

/* ShadowRoot (WHATWG DOM §4.8) */
zdom_node *zdom_attach_shadow(zdom_document *doc, zdom_node *host, uint8_t mode); /* 0=open, 1=closed */
zdom_node *zdom_get_shadow_root(const zdom_document *doc, const zdom_node *host);
zdom_status zdom_shadow_slot_assigned_nodes(const zdom_document *doc, const zdom_node *shadow_root, const zdom_node *slot_node, zdom_node ***out_nodes, size_t *out_len);

/* Range (WHATWG DOM §5) */
zdom_range *zdom_range_create(const zdom_document *doc);
void zdom_range_destroy(zdom_range *range);
void zdom_range_set_start(zdom_range *range, zdom_node *node, size_t offset);
void zdom_range_set_end(zdom_range *range, zdom_node *node, size_t offset);
void zdom_range_select_node_contents(zdom_range *range, zdom_node *node);
zdom_status zdom_range_delete_contents(zdom_range *range, zdom_document *doc);
zdom_node *zdom_range_extract_contents(zdom_range *range, zdom_document *doc);
zdom_node *zdom_range_clone_contents(const zdom_range *range, zdom_document *doc);
zdom_status zdom_range_to_string(const zdom_range *range, char **out_ptr, size_t *out_len);

#ifdef __cplusplus
}
#endif

#endif /* ZDOM_H */
