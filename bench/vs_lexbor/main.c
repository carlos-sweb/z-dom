#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "zdom.h"
#include "lexbor/html/html.h"
#include "lexbor/css/css.h"
#include "lexbor/selectors/selectors.h"

static double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec / 1e6;
}

static int cmp_double(const void *a, const void *b) {
    double da = *(const double *)a;
    double db = *(const double *)b;
    return (da > db) - (da < db);
}

static double median(double *arr, size_t n) {
    qsort(arr, n, sizeof(double), cmp_double);
    return (n % 2 == 1) ? arr[n / 2] : 0.5 * (arr[n / 2 - 1] + arr[n / 2]);
}

/* Generate deterministic ~200KB HTML5 document with 2000 cards */
static char *generate_html(size_t cards, size_t *out_len) {
    size_t cap = cards * 160 + 1024;
    char *buf = (char *)malloc(cap);
    size_t len = 0;
    len += (size_t)snprintf(buf + len, cap - len,
        "<!DOCTYPE html><html><head><style>"
        ":root { --accent: rgb(255, 99, 71); --base: 100px; }"
        ".card.featured { color: var(--accent); width: calc(var(--base) + 24px); }"
        ".card:hover { color: rgb(0, 128, 255); }"
        "</style></head><body><main id=\"app\">");
    for (size_t i = 0; i < cards; i++) {
        const char *cls = (i % 5 == 0) ? "card featured" : "card";
        len += (size_t)snprintf(buf + len, cap - len,
            "<section class=\"%s\" data-idx=\"%zu\">"
            "<h2 class=\"title\">Item %zu</h2>"
            "<p class=\"desc\">Description for card %zu</p>"
            "<a href=\"/item/%zu\" class=\"link\">Open</a>"
            "</section>",
            cls, i, i, i, i);
    }
    len += (size_t)snprintf(buf + len, cap - len, "</main></body></html>");
    *out_len = len;
    return buf;
}

static const char *SELECTORS[] = {
    "section.card.featured",
    "section.card > h2.title",
    "a.link[href]",
    "main#app section p.desc",
};
#define NUM_SELECTORS (sizeof(SELECTORS) / sizeof(SELECTORS[0]))

static lxb_status_t lxb_match_cb(lxb_dom_node_t *node, lxb_css_selector_specificity_t spec, void *ctx) {
    (void)node;
    (void)spec;
    size_t *cnt = (size_t *)ctx;
    (*cnt)++;
    return LXB_STATUS_OK;
}

static lxb_status_t lxb_ser_cb(const lxb_char_t *data, size_t len, void *ctx) {
    (void)data;
    size_t *total = (size_t *)ctx;
    *total += len;
    return LXB_STATUS_OK;
}

int main(void) {
    const size_t WARMUP = 2;
    const size_t ITERS = 10;

    size_t html_len = 0;
    char *html = generate_html(1000, &html_len); /* ~160KB, 5000+ elems */

    /* --- Parity check: querySelectorAll --- */
    size_t z_matches = 0;
    {
        zdom_document *doc = zdom_document_parse(html, html_len);
        zdom_node *root = zdom_document_root(doc);
        for (size_t s = 0; s < NUM_SELECTORS; s++) {
            zdom_node **nodes = NULL;
            size_t n = 0;
            zdom_query_selector_all(root, SELECTORS[s], strlen(SELECTORS[s]), &nodes, &n);
            z_matches += n;
            zdom_node_list_destroy(nodes, n);
        }
        zdom_document_destroy(doc);
    }

    size_t l_matches = 0;
    {
        lxb_html_document_t *doc = lxb_html_document_create();
        lxb_html_document_parse(doc, (const lxb_char_t *)html, html_len);
        lxb_css_parser_t *parser = lxb_css_parser_create();
        lxb_css_parser_init(parser, NULL);
        lxb_selectors_t *selectors = lxb_selectors_create();
        lxb_selectors_init(selectors);
        for (size_t s = 0; s < NUM_SELECTORS; s++) {
            lxb_css_selector_list_t *list = lxb_css_selectors_parse(parser, (const lxb_char_t *)SELECTORS[s], strlen(SELECTORS[s]));
            lxb_selectors_find(selectors, lxb_dom_interface_node(doc), list, lxb_match_cb, &l_matches);
            lxb_css_selector_list_destroy_memory(list);
        }
        lxb_selectors_destroy(selectors, true);
        lxb_css_parser_destroy(parser, true);
        lxb_html_document_destroy(doc);
    }

    printf("=== z-dom v1.0.0 vs lexbor v2.6.0 (CLOCK_MONOTONIC, warmup %zu, iters %zu, median) ===\n", WARMUP, ITERS);
    printf("Payload: %zu bytes (1000 cards) | matches z-dom=%zu lexbor=%zu | parity=%s\n\n",
           html_len, z_matches, l_matches, (z_matches == l_matches) ? "EXACT" : "MISMATCH");

    double z_times[10], l_times[10];

    /* --- Bench 1: Parse + 4x querySelectorAll --- */
    for (size_t it = 0; it < WARMUP + ITERS; it++) {
        double t0 = now_ms();
        zdom_document *doc = zdom_document_parse(html, html_len);
        zdom_node *root = zdom_document_root(doc);
        volatile size_t sink = 0;
        for (size_t s = 0; s < NUM_SELECTORS; s++) {
            zdom_node **nodes = NULL;
            size_t n = 0;
            zdom_query_selector_all(root, SELECTORS[s], strlen(SELECTORS[s]), &nodes, &n);
            sink += n;
            zdom_node_list_destroy(nodes, n);
        }
        (void)sink;
        zdom_document_destroy(doc);
        double dt = now_ms() - t0;
        if (it >= WARMUP) z_times[it - WARMUP] = dt;
    }

    for (size_t it = 0; it < WARMUP + ITERS; it++) {
        double t0 = now_ms();
        lxb_html_document_t *doc = lxb_html_document_create();
        lxb_html_document_parse(doc, (const lxb_char_t *)html, html_len);
        lxb_css_parser_t *parser = lxb_css_parser_create();
        lxb_css_parser_init(parser, NULL);
        lxb_selectors_t *selectors = lxb_selectors_create();
        lxb_selectors_init(selectors);
        size_t sink = 0;
        for (size_t s = 0; s < NUM_SELECTORS; s++) {
            lxb_css_selector_list_t *list = lxb_css_selectors_parse(parser, (const lxb_char_t *)SELECTORS[s], strlen(SELECTORS[s]));
            lxb_selectors_find(selectors, lxb_dom_interface_node(doc), list, lxb_match_cb, &sink);
            lxb_css_selector_list_destroy_memory(list);
        }
        lxb_selectors_destroy(selectors, true);
        lxb_css_parser_destroy(parser, true);
        lxb_html_document_destroy(doc);
        double dt = now_ms() - t0;
        if (it >= WARMUP) l_times[it - WARMUP] = dt;
    }

    double zm1 = median(z_times, ITERS);
    double lm1 = median(l_times, ITERS);
    printf("1. Parse + 4x querySelectorAll:\n");
    printf("   z-dom:  %6.2f ms | lexbor: %6.2f ms | ratio z/l = %.2f (%s faster)\n\n",
           zm1, lm1, zm1 / lm1, (zm1 < lm1) ? "z-dom" : "lexbor");

    /* --- Bench 2: Bulk DOM Mutation (2000 elems + attrs + serialize) --- */
    const size_t MUT_N = 2000;
    for (size_t it = 0; it < WARMUP + ITERS; it++) {
        double t0 = now_ms();
        zdom_document *doc = zdom_document_parse("<ul id=\"list\"></ul>", 20);
        zdom_node *ul = zdom_document_get_element_by_id(doc, "list", 4);
        for (size_t i = 0; i < MUT_N; i++) {
            zdom_node *li = zdom_create_element(doc, "li", 2);
            zdom_set_attribute(doc, li, "class", 5, "row active", 10);
            zdom_set_attribute(doc, li, "data-id", 7, "12345", 5);
            zdom_node *tx = zdom_create_text(doc, "Row item", 8);
            zdom_append_child(doc, li, tx);
            zdom_append_child(doc, ul, li);
        }
        char *ser = NULL;
        size_t ser_len = 0;
        zdom_serialize_document(doc, &ser, &ser_len);
        zdom_string_destroy(ser, ser_len);
        zdom_document_destroy(doc);
        double dt = now_ms() - t0;
        if (it >= WARMUP) z_times[it - WARMUP] = dt;
    }

    for (size_t it = 0; it < WARMUP + ITERS; it++) {
        double t0 = now_ms();
        lxb_html_document_t *doc = lxb_html_document_create();
        lxb_html_document_parse(doc, (const lxb_char_t *)"<ul id=\"list\"></ul>", 20);
        lxb_dom_node_t *ul = lxb_dom_interface_node(doc->body)->first_child;
        for (size_t i = 0; i < MUT_N; i++) {
            lxb_dom_element_t *li = lxb_dom_document_create_element(&doc->dom_document, (const lxb_char_t *)"li", 2, NULL);
            lxb_dom_element_set_attribute(li, (const lxb_char_t *)"class", 5, (const lxb_char_t *)"row active", 10);
            lxb_dom_element_set_attribute(li, (const lxb_char_t *)"data-id", 7, (const lxb_char_t *)"12345", 5);
            lxb_dom_text_t *tx = lxb_dom_document_create_text_node(&doc->dom_document, (const lxb_char_t *)"Row item", 8);
            lxb_dom_node_insert_child(lxb_dom_interface_node(li), lxb_dom_interface_node(tx));
            lxb_dom_node_insert_child(ul, lxb_dom_interface_node(li));
        }
        size_t total = 0;
        lxb_html_serialize_tree_cb(lxb_dom_interface_node(doc), lxb_ser_cb, &total);
        lxb_html_document_destroy(doc);
        double dt = now_ms() - t0;
        if (it >= WARMUP) l_times[it - WARMUP] = dt;
    }

    double zm2 = median(z_times, ITERS);
    double lm2 = median(l_times, ITERS);
    printf("2. Bulk DOM Mutation (2000 elems + 4000 attrs + serialize):\n");
    printf("   z-dom:  %6.2f ms | lexbor: %6.2f ms | ratio z/l = %.2f (%s faster)\n\n",
           zm2, lm2, zm2 / lm2, (zm2 < lm2) ? "z-dom" : "lexbor");

    /* --- Bench 3: z-dom CSSOM getComputedStyle (200 featured cards, var()+calc()+:hover) --- */
    {
        zdom_document *doc = zdom_document_parse(html, html_len);
        zdom_node *root = zdom_document_root(doc);
        zdom_node **cards = NULL;
        size_t n_cards = 0;
        zdom_query_selector_all(root, "section.card.featured", 21, &cards, &n_cards);
        for (size_t it = 0; it < WARMUP + ITERS; it++) {
            double t0 = now_ms();
            double sum_w = 0.0;
            for (size_t i = 0; i < n_cards; i++) {
                zdom_computed *cs = zdom_get_computed_style(doc, cards[i], NULL);
                double px = 0.0;
                zdom_computed_get_length_px(cs, "width", 5, &px);
                sum_w += px;
                zdom_computed_destroy(cs);
            }
            (void)sum_w;
            double dt = now_ms() - t0;
            if (it >= WARMUP) z_times[it - WARMUP] = dt;
        }
        zdom_node_list_destroy(cards, n_cards);
        zdom_document_destroy(doc);
        printf("3. z-dom CSSOM getComputedStyle (%zu elems, var()+calc() cascade):\n", n_cards);
        printf("   z-dom:  %6.2f ms (%.1f us/elem)\n", median(z_times, ITERS), (median(z_times, ITERS) * 1000.0) / (double)n_cards);
    }

    free(html);
    return 0;
}
