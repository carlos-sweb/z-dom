#include "zdom.h"
#include <stdio.h>
#include <string.h>

#define CHECK(cond, msg) do { if (!(cond)) { fprintf(stderr, "FAIL: %s\n", msg); return 1; } } while (0)

static int g_clicks = 0;

static void on_click(zdom_event *ev, void *ctx) {
    int *counter = (int *)ctx;
    (*counter)++;
    if (ev->phase == 2) {
        ev->default_prevented = 1;
    }
}

int main(void) {
    CHECK(zdom_abi_version() == 1, "abi version");
    const char *ver = zdom_version();
    CHECK(ver != NULL && strlen(ver) > 0, "version");
    printf("z-dom C-ABI v%u (%s)\n", zdom_abi_version(), ver);

    /* NULL safety */
    zdom_document_destroy(NULL);
    zdom_computed_destroy(NULL);
    zdom_string_destroy(NULL, 0);

    const char *html =
        "<!DOCTYPE html><html><head><style>"
        ":root { --accent: #ff6347; }"
        "#app .card.active { color: var(--accent); width: calc(100px + 24px); }"
        "</style></head><body>"
        "<section id=\"app\"><div class=\"card\">Initial</div></section>"
        "</body></html>";

    zdom_document *doc = zdom_document_parse(html, strlen(html));
    CHECK(doc != NULL, "parse doc");

    zdom_node *root = zdom_document_root(doc);
    zdom_node *card = zdom_query_selector(root, "#app .card", 10);
    CHECK(card != NULL, "querySelector #app .card");

    /* UmbrellaJS-style chain in C: addClass + setAttribute + setInnerHtml + on + trigger */
    CHECK(zdom_classlist_add(doc, card, "active", 6) == ZDOM_OK, "classList.add");
    CHECK(zdom_set_attribute(doc, card, "data-ready", 10, "true", 4) == ZDOM_OK, "setAttribute");
    CHECK(zdom_set_inner_html(doc, card, "<p class=\"msg\">Hola z-dom</p>", 29) == ZDOM_OK, "setInnerHtml");

    zdom_node *msg = zdom_query_selector(root, "#app .card.active .msg", 22);
    CHECK(msg != NULL, "querySelector mutated DOM");

    char *txt = NULL;
    size_t txt_len = 0;
    CHECK(zdom_node_text_content(msg, &txt, &txt_len) == ZDOM_OK, "textContent");
    CHECK(txt_len == 10 && memcmp(txt, "Hola z-dom", 10) == 0, "textContent value");
    zdom_string_destroy(txt, txt_len);

    /* Computed style after mutation */
    zdom_computed *cs = zdom_get_computed_style(doc, card, NULL);
    CHECK(cs != NULL, "getComputedStyle");
    float r = 0, g = 0, b = 0, a = 0;
    double w = 0;
    CHECK(zdom_computed_get_color(cs, "color", 5, &r, &g, &b, &a) == ZDOM_OK, "get color");
    CHECK(zdom_computed_get_length_px(cs, "width", 5, &w) == ZDOM_OK, "get width");
    CHECK(r > 0.99f && w > 123.5 && w < 124.5, "computed values");
    zdom_computed_destroy(cs);

    /* EventTarget capture + target + bubble */
    zdom_node *app = zdom_document_get_element_by_id(doc, "app", 3);
    CHECK(zdom_add_event_listener(doc, app, "click", 5, on_click, &g_clicks, 1) == ZDOM_OK, "add capture");
    CHECK(zdom_add_event_listener(doc, card, "click", 5, on_click, &g_clicks, 0) == ZDOM_OK, "add target");
    CHECK(zdom_add_event_listener(doc, app, "click", 5, on_click, &g_clicks, 0) == ZDOM_OK, "add bubble");

    int not_canceled = zdom_dispatch_event(doc, card, "click", 5, 1, 1);
    CHECK(not_canceled == 0, "event canceled by target");
    CHECK(g_clicks == 3, "capture + target + bubble = 3 calls");

    zdom_document_destroy(doc);
    printf("z-dom C-ABI assertions OK!\n");
    return 0;
}
