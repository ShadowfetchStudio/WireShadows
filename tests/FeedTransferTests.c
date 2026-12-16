// Exercise the same callbacks as libcurl using synthetic peers and buffers.
// No network, certificate exceptions or mock routes in the shipping binary.
#include "../Sources/Native/FeedTransfer.c"
#include <assert.h>

int main(void) {
    const char *blocked[] = {
        "0.0.0.0", "10.2.3.4", "127.1.2.3", "100.64.0.1", "100.127.255.255", "169.254.1.1",
        "172.16.0.1", "172.31.255.255", "192.0.0.1", "192.0.2.3", "192.168.0.1", "192.88.99.1",
        "192.31.196.123", "192.52.193.5", "192.175.48.7", "198.18.1.1", "198.19.0.1",
        "198.51.100.5", "203.0.113.5", "224.1.2.3", "255.255.255.255", "::", "::1", "::ffff:127.0.0.1",
        "64:ff9b::a00:1", "100::1", "2001::1", "2001:db8::1", "2002:7f00:1::1", "2620:4f:8000::1",
        "3fff::1", "fc00::1", "fdab::1", "fe80::1", "ff02::1", NULL
    };
    WSFeedTransfer *state = ws_feed_create();
    assert(state);
    for (int i = 0; blocked[i]; i++) {
        struct { struct curl_sockaddr addr; struct sockaddr_storage extra; } peer = {0};
        int family = strchr(blocked[i], ':') ? AF_INET6 : AF_INET;
        peer.addr.family = family;
        peer.addr.socktype = SOCK_STREAM;
        peer.addr.addrlen = family == AF_INET ? sizeof(struct sockaddr_in) : sizeof(struct sockaddr_in6);
        struct sockaddr_in *v4 = (struct sockaddr_in *)&peer.addr.addr;
        struct sockaddr_in6 *v6 = (struct sockaddr_in6 *)&peer.addr.addr;
        v4->sin_port = htons(443);
        void *ip = family == AF_INET ? (void *)&v4->sin_addr : (void *)&v6->sin6_addr;
        assert(inet_pton(family, blocked[i], ip) == 1);
        assert(!ws_feed_public_address(ip, family == AF_INET ? 4 : 16));
        state->blocked = false;
        assert(open_public_socket(state, CURLSOCKTYPE_IPCXN, &peer.addr) == CURL_SOCKET_BAD);
        assert(state->blocked);
    }
    struct in_addr v4;
    struct in6_addr v6;
    assert(inet_pton(AF_INET, "93.184.216.34", &v4) && ws_feed_public_address(&v4, sizeof v4));
    assert(inet_pton(AF_INET6, "2606:2800:220:1:248:1893:25c8:1946", &v6) && ws_feed_public_address(&v6, sizeof v6));
    assert(!ws_feed_public_address(&v4, 3));

    char chunk[16384] = {0};
    for (int i = 0; i < 256; i++) assert(body_bytes(chunk, 1, sizeof chunk, state) == sizeof chunk);
    assert(ws_feed_length(state) == 4194304);
    assert(body_bytes(chunk, 1, 1, state) == 0 && state->oversized);
    assert(!valid_value("okay\r\ninjected", 14));
    char etag[] = "eTAG: \"v1\"\r\n", time[] = "Retry-After: 60\r\n";
    assert(header_line(etag, 1, strlen(etag), state) == strlen(etag));
    assert(header_line(time, 1, strlen(time), state) == strlen(time));
    assert(!strcmp(ws_feed_etag(state), "\"v1\"") && !strcmp(ws_feed_retry_after(state), "60"));
    char next[] = "HTTP/2 200\r\n";
    assert(header_line(next, 1, strlen(next), state) == strlen(next));
    assert(!*ws_feed_etag(state) && !*ws_feed_retry_after(state));
    // R2-D4: an oversized error response (non-2xx) must not mark oversized or lose Retry-After.
    state->oversized = false;
    state->length = 0;
    char err_status[] = "HTTP/1.1 429 Too Many Requests\r\n";
    char err_retry[] = "Retry-After: 120\r\n";
    assert(header_line(err_status, 1, strlen(err_status), state) == strlen(err_status));
    assert(header_line(err_retry, 1, strlen(err_retry), state) == strlen(err_retry));
    assert(body_bytes(chunk, 1, sizeof chunk, state) == 0);
    assert(!state->oversized);
    assert(!strcmp(ws_feed_retry_after(state), "120"));
    assert(header_line(chunk, 1, WS_HEADERS_MAX + 1, state) == 0);
    assert(progress(state, 0, 0, 0, 0) == 0);
    ws_feed_cancel(state);
    assert(progress(state, 0, 0, 0, 0) == 1);
    assert(ws_feed_get(state, "https://example.org", "fixture", NULL, NULL, 0) == WS_FEED_CANCELLED);
    ws_feed_destroy(state);
    return 0;
}
