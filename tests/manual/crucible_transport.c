// Drive the shipping libcurl transport (Sources/Native/FeedTransfer.c) against
// loopback test servers. Test-only: the setopt shim below lets the unchanged
// transport speak plain HTTP to 127.0.0.1, because the shipping socket policy
// accepts only public addresses on port 443. Body, header, decoding, timeout,
// redirect and cancellation handling are the shipping code paths.
//
// Usage: transport-fuzz [--repeat N] [--cancel-ms N] [--redirect-ms N] <url> [etag] [modified]
// Prints one JSON object per request.
#include <curl/curl.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <pthread.h>
#include <unistd.h>
#include <time.h>

static long timeout_cap(void) {
    const char *value = getenv("WS_TEST_TIMEOUT_MS");
    return value ? atol(value) : 0;
}

// Loopback stand-in for open_public_socket: same contract, loopback only.
static curl_socket_t test_socket(void *context, curlsocktype purpose, struct curl_sockaddr *peer);

#undef curl_easy_setopt
static CURLcode ws_test_setopt(CURL *easy, CURLoption option, ...) {
    va_list args;
    va_start(args, option);
    CURLcode code;
    if (option < CURLOPTTYPE_OBJECTPOINT) {
        long value = va_arg(args, long);
        if ((option == CURLOPT_TIMEOUT_MS || option == CURLOPT_CONNECTTIMEOUT_MS) && timeout_cap() > 0 && value > timeout_cap())
            value = timeout_cap();
        code = curl_easy_setopt(easy, option, value);
    } else if (option < CURLOPTTYPE_FUNCTIONPOINT) {
        void *value = va_arg(args, void *);
        if (option == CURLOPT_PROTOCOLS_STR || option == CURLOPT_REDIR_PROTOCOLS_STR) value = "http,https";
        if (option == CURLOPT_OPENSOCKETDATA) { code = curl_easy_setopt(easy, option, value); va_end(args); return code; }
        code = curl_easy_setopt(easy, option, value);
    } else if (option < CURLOPTTYPE_OFF_T) {
        void (*value)(void) = va_arg(args, void (*)(void));
        if (option == CURLOPT_OPENSOCKETFUNCTION) value = (void (*)(void))test_socket;
        code = curl_easy_setopt(easy, option, value);
    } else {
        curl_off_t value = va_arg(args, curl_off_t);
        code = curl_easy_setopt(easy, option, value);
    }
    va_end(args);
    return code;
}
#define curl_easy_setopt(handle, option, value) ws_test_setopt(handle, option, value)

#include "../../Sources/Native/FeedTransfer.c"

static curl_socket_t test_socket(void *context, curlsocktype purpose, struct curl_sockaddr *peer) {
    WSFeedTransfer *transfer = context;
    if (purpose != CURLSOCKTYPE_IPCXN || peer->socktype != SOCK_STREAM || atomic_load(&transfer->cancelled))
        return CURL_SOCKET_BAD;
    if (peer->family == AF_INET && peer->addrlen >= sizeof(struct sockaddr_in)) {
        const struct sockaddr_in *v4 = (const struct sockaddr_in *)&peer->addr;
        if (ntohl(v4->sin_addr.s_addr) == INADDR_LOOPBACK) return socket(peer->family, peer->socktype, peer->protocol);
    }
    transfer->blocked = true;
    return CURL_SOCKET_BAD;
}

struct canceller { WSFeedTransfer *transfer; long ms; };
static void *cancel_later(void *raw) {
    struct canceller *c = raw;
    usleep((useconds_t)c->ms * 1000);
    ws_feed_cancel(c->transfer);
    return NULL;
}

static double now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000.0 + t.tv_nsec / 1e6;
}

static void print_string(const char *s) {
    putchar('"');
    for (; *s; s++) {
        unsigned char c = (unsigned char)*s;
        if (c == '"' || c == '\\') printf("\\%c", c);
        else if (c < 32 || c > 126) printf("\\u%04x", c);
        else putchar(c);
    }
    putchar('"');
}

int main(int argc, char **argv) {
    int repeat = 1;
    long cancel_ms = -1, redirect_ms = 0;
    int i = 1;
    for (; i < argc && !strncmp(argv[i], "--", 2); i += 2) {
        if (i + 1 >= argc) return 2;
        if (!strcmp(argv[i], "--repeat")) repeat = atoi(argv[i + 1]);
        else if (!strcmp(argv[i], "--cancel-ms")) cancel_ms = atol(argv[i + 1]);
        else if (!strcmp(argv[i], "--redirect-ms")) redirect_ms = atol(argv[i + 1]);
        else return 2;
    }
    if (i >= argc) return 2;
    const char *url = argv[i], *etag = i + 1 < argc ? argv[i + 1] : NULL, *modified = i + 2 < argc ? argv[i + 2] : NULL;
    for (int n = 0; n < repeat; n++) {
        WSFeedTransfer *transfer = ws_feed_create();
        if (!transfer) return 3;
        pthread_t thread;
        struct canceller c = {transfer, cancel_ms};
        if (cancel_ms >= 0) pthread_create(&thread, NULL, cancel_later, &c);
        double start = now_ms();
        int code = ws_feed_get(transfer, url, "WireShadows-Crucible/1", etag, modified, redirect_ms);
        double elapsed = now_ms() - start;
        if (cancel_ms >= 0) pthread_join(thread, NULL);
        size_t length = ws_feed_length(transfer);
        // Touch every byte the transport reports, so a bounds error would surface under ASan.
        unsigned long sum = 0;
        const uint8_t *data = ws_feed_data(transfer);
        for (size_t k = 0; k < length; k++) sum += data[k];
        printf("{\"code\":%d,\"length\":%zu,\"sum\":%lu,\"ms\":%.1f,\"etag\":", code, length, sum, elapsed);
        print_string(ws_feed_etag(transfer));
        printf(",\"modified\":");
        print_string(ws_feed_modified(transfer));
        printf(",\"retry_after\":");
        print_string(ws_feed_retry_after(transfer));
        printf(",\"oversized\":%s,\"headers\":%zu}\n", transfer->oversized ? "true" : "false", transfer->headers);
        fflush(stdout);
        ws_feed_destroy(transfer);
    }
    return 0;
}
