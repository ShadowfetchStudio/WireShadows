// The system libcurl socket callback sees the actual resolved peer. A separate
// lookup followed by a URLSession request could connect to a different address.
// https://curl.se/libcurl/c/CURLOPT_OPENSOCKETFUNCTION.html
#include "FeedTransfer.h"
#include <arpa/inet.h>
#include <curl/curl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>

#define WS_BODY_MAX (4 * 1024 * 1024)
#define WS_HEADERS_MAX (64 * 1024)
#define WS_FIELD_MAX 1024

struct WSFeedTransfer {
    atomic_bool cancelled;
    bool blocked;
    bool oversized;
    bool error_body;
    bool follow_redirects;
    int status;
    size_t length;
    size_t headers;
    char etag[WS_FIELD_MAX + 1];
    char modified[WS_FIELD_MAX + 1];
    char retry_after[WS_FIELD_MAX + 1];
    uint8_t data[WS_BODY_MAX];
};

static pthread_once_t once = PTHREAD_ONCE_INIT;
static CURLcode init_result = CURLE_FAILED_INIT;

static void prepare_curl(void) { init_result = curl_global_init(CURL_GLOBAL_DEFAULT); }

WSFeedTransfer *ws_feed_create(void) {
    WSFeedTransfer *transfer = calloc(1, sizeof(WSFeedTransfer));
    if (transfer) atomic_init(&transfer->cancelled, false);
    return transfer;
}

void ws_feed_cancel(WSFeedTransfer *transfer) { atomic_store(&transfer->cancelled, true); }
void ws_feed_destroy(WSFeedTransfer *transfer) { free(transfer); }
const uint8_t *ws_feed_data(const WSFeedTransfer *transfer) { return transfer->data; }
size_t ws_feed_length(const WSFeedTransfer *transfer) { return transfer->length; }
const char *ws_feed_etag(const WSFeedTransfer *transfer) { return transfer->etag; }
const char *ws_feed_modified(const WSFeedTransfer *transfer) { return transfer->modified; }
const char *ws_feed_retry_after(const WSFeedTransfer *transfer) { return transfer->retry_after; }

// Conservative allowlist. Exclude special-use networks, including anycast,
// documentation, transition technologies, private and local address space.
// https://www.iana.org/assignments/iana-ipv4-special-registry/
// https://www.iana.org/assignments/iana-ipv6-special-registry/
bool ws_feed_public_address(const void *address, size_t length) {
    if (!address) return false;
    const uint8_t *ip = address;
    if (length == 4) {
        if (ip[0] == 0 || ip[0] == 10 || ip[0] == 127 || ip[0] >= 224) return false;
        if (ip[0] == 100 && (ip[1] & 0xc0) == 64) return false;
        if (ip[0] == 169 && ip[1] == 254) return false;
        if (ip[0] == 172 && (ip[1] & 0xf0) == 16) return false;
        if (ip[0] == 192 && (ip[1] == 168 ||
            (ip[1] == 0 && (ip[2] == 0 || ip[2] == 2)) ||
            (ip[1] == 31 && ip[2] == 196) || (ip[1] == 52 && ip[2] == 193) ||
            (ip[1] == 88 && ip[2] == 99) || (ip[1] == 175 && ip[2] == 48))) return false;
        if (ip[0] == 198 && ((ip[1] & 0xfe) == 18 || (ip[1] == 51 && ip[2] == 100))) return false;
        if (ip[0] == 203 && ip[1] == 0 && ip[2] == 113) return false;
        return true;
    }
    if (length != 16 || (ip[0] & 0xe0) != 0x20) return false;
    if (ip[0] == 0x20 && ip[1] == 1 &&
        (ip[2] < 2 || (ip[2] == 0x0d && ip[3] == 0xb8))) return false;
    if (ip[0] == 0x20 && ip[1] == 2) return false;
    if (ip[0] == 0x26 && ip[1] == 0x20 && ip[2] == 0x00 && ip[3] == 0x4f &&
        ip[4] == 0x80 && ip[5] == 0x00) return false;
    if (ip[0] == 0x3f && ip[1] == 0xff && (ip[2] & 0xf0) == 0) return false;
    return true;
}

static curl_socket_t open_public_socket(void *context, curlsocktype purpose, struct curl_sockaddr *peer) {
    WSFeedTransfer *transfer = context;
    bool allowed = false;
    if (purpose != CURLSOCKTYPE_IPCXN || peer->socktype != SOCK_STREAM ||
        atomic_load(&transfer->cancelled)) return CURL_SOCKET_BAD;
    if (peer->family == AF_INET && peer->addrlen >= sizeof(struct sockaddr_in)) {
        const struct sockaddr_in *v4 = (const struct sockaddr_in *)&peer->addr;
        allowed = ntohs(v4->sin_port) == 443 && ws_feed_public_address(&v4->sin_addr, sizeof v4->sin_addr);
    } else if (peer->family == AF_INET6 && peer->addrlen >= sizeof(struct sockaddr_in6)) {
        const struct sockaddr_in6 *v6 = (const struct sockaddr_in6 *)&peer->addr;
        allowed = ntohs(v6->sin6_port) == 443 && v6->sin6_scope_id == 0 &&
            ws_feed_public_address(&v6->sin6_addr, sizeof v6->sin6_addr);
    }
    if (!allowed) {
        transfer->blocked = true;
        return CURL_SOCKET_BAD;
    }
    return socket(peer->family, peer->socktype, peer->protocol);
}

static int progress(void *context, curl_off_t total, curl_off_t received, curl_off_t up, curl_off_t sent) {
    (void)total; (void)received; (void)up; (void)sent;
    return atomic_load(&((WSFeedTransfer *)context)->cancelled) ? 1 : 0;
}

static size_t body_bytes(char *ptr, size_t size, size_t n, void *context) {
    WSFeedTransfer *transfer = context;
    // Redirect bodies are discarded while libcurl follows Location headers.
    if (transfer->follow_redirects && transfer->status >= 300 && transfer->status < 400) {
        return size * n;
    }
    // Do not buffer or reject oversized error bodies (e.g. 429/503 pages); stop
    // reading immediately so the HTTP status code and Retry-After are preserved.
    if (transfer->status > 0 && (transfer->status < 200 || transfer->status >= 300)) {
        transfer->error_body = true;
        return 0;
    }
    if (size != 1 || n > WS_BODY_MAX - transfer->length) {
        transfer->oversized = true;
        return 0;
    }
    memcpy(transfer->data + transfer->length, ptr, n);
    transfer->length += n;
    return n;
}

static bool valid_value(const char *p, size_t length) {
    if (length == 0 || length > WS_FIELD_MAX) return false;
    for (size_t i = 0; i < length; i++) {
        if ((unsigned char)p[i] < 32 || (unsigned char)p[i] > 126) return false;
    }
    return true;
}

static size_t header_line(char *p, size_t size, size_t length, void *context) {
    WSFeedTransfer *transfer = context;
    if (size != 1 || length > WS_HEADERS_MAX - transfer->headers) {
        transfer->oversized = true;
        return 0;
    }
    transfer->headers += length;
    // A redirect or an informational response starts a new header block.
    if (length >= 5 && !memcmp(p, "HTTP/", 5)) {
        transfer->etag[0] = transfer->modified[0] = transfer->retry_after[0] = 0;
        transfer->status = 0;
        transfer->error_body = false;
        size_t pos = 5;
        while (pos < length && p[pos] != ' ' && p[pos] != '\t') pos++;
        while (pos < length && (p[pos] == ' ' || p[pos] == '\t')) pos++;
        if (pos + 3 <= length &&
            p[pos] >= '0' && p[pos] <= '9' &&
            p[pos + 1] >= '0' && p[pos + 1] <= '9' &&
            p[pos + 2] >= '0' && p[pos + 2] <= '9') {
            transfer->status = (p[pos] - '0') * 100 + (p[pos + 1] - '0') * 10 + (p[pos + 2] - '0');
        }
    }
    const char *names[] = {"ETag:", "Last-Modified:", "Retry-After:"};
    char *values[] = {transfer->etag, transfer->modified, transfer->retry_after};
    for (size_t i = 0; i < 3; i++) {
        size_t start = strlen(names[i]), end = length;
        if (length <= start || strncasecmp(p, names[i], start) != 0) continue;
        while (start < end && (p[start] == ' ' || p[start] == '\t')) start++;
        while (end > start && strchr(" \t\r\n", p[end - 1]) != NULL) end--;
        if (valid_value(p + start, end - start)) {
            memcpy(values[i], p + start, end - start);
            values[i][end - start] = 0;
        }
        break;
    }
    return length;
}

static bool add_validator(struct curl_slist **headers, const char *name, const char *value) {
    if (!value || !valid_value(value, strlen(value))) return true;
    char line[WS_FIELD_MAX + 64];
    snprintf(line, sizeof line, "%s: %s", name, value);
    struct curl_slist *list = curl_slist_append(*headers, line);
    if (!list) return false;
    *headers = list;
    return true;
}

int ws_feed_get(WSFeedTransfer *transfer, const char *url, const char *agent,
                const char *etag, const char *last_modified, long redirect_timeout_ms) {
    if (atomic_load(&transfer->cancelled)) return WS_FEED_CANCELLED;
    if (pthread_once(&once, prepare_curl) || init_result != CURLE_OK) return WS_FEED_FAILED;
    CURL *easy = curl_easy_init();
    if (!easy) return WS_FEED_FAILED;
    int result = WS_FEED_FAILED;
    long status = 0;
    struct curl_slist *headers = curl_slist_append(NULL,
        redirect_timeout_ms > 0 ? "Accept: */*" : "Accept: application/rss+xml, application/atom+xml, application/xml, text/xml");
    if (!headers || !add_validator(&headers, "If-None-Match", etag) ||
        !add_validator(&headers, "If-Modified-Since", last_modified)) goto cleanup;
#define SET(option, value) do { if (curl_easy_setopt(easy, option, value) != CURLE_OK) goto cleanup; } while (0)
    SET(CURLOPT_URL, url);
    SET(CURLOPT_USERAGENT, agent);
    SET(CURLOPT_HTTPHEADER, headers);
    SET(CURLOPT_PROTOCOLS_STR, "https");
    SET(CURLOPT_DISALLOW_USERNAME_IN_URL, 1L);
    SET(CURLOPT_FOLLOWLOCATION, redirect_timeout_ms > 0 ? 1L : 0L);
    transfer->follow_redirects = redirect_timeout_ms > 0;
    SET(CURLOPT_REDIR_PROTOCOLS_STR, "https");
    SET(CURLOPT_MAXREDIRS, 4L);
    SET(CURLOPT_PROXY, "");
    SET(CURLOPT_NETRC, (long)CURL_NETRC_IGNORED);
    SET(CURLOPT_SSL_VERIFYPEER, 1L);
    SET(CURLOPT_SSL_VERIFYHOST, 2L);
    SET(CURLOPT_SSLVERSION, (long)CURL_SSLVERSION_TLSv1_2);
    SET(CURLOPT_NOSIGNAL, 1L);
    SET(CURLOPT_TIMEOUT_MS, redirect_timeout_ms > 0 ? redirect_timeout_ms : 14000L);
    SET(CURLOPT_CONNECTTIMEOUT_MS, 8000L);
    SET(CURLOPT_OPENSOCKETFUNCTION, open_public_socket);
    SET(CURLOPT_OPENSOCKETDATA, transfer);
    SET(CURLOPT_ACCEPT_ENCODING, "gzip, deflate");
    SET(CURLOPT_MAXFILESIZE_LARGE, (curl_off_t)WS_BODY_MAX);
    SET(CURLOPT_WRITEFUNCTION, body_bytes);
    SET(CURLOPT_WRITEDATA, transfer);
    SET(CURLOPT_HEADERFUNCTION, header_line);
    SET(CURLOPT_HEADERDATA, transfer);
    SET(CURLOPT_NOPROGRESS, 0L);
    SET(CURLOPT_XFERINFOFUNCTION, progress);
    SET(CURLOPT_XFERINFODATA, transfer);
#undef SET
    CURLcode code = curl_easy_perform(easy);
    long resp = 0;
    bool has_status = curl_easy_getinfo(easy, CURLINFO_RESPONSE_CODE, &resp) == CURLE_OK && resp > 0;
    if (atomic_load(&transfer->cancelled)) result = WS_FEED_CANCELLED;
    else if (transfer->error_body && has_status && (resp < 200 || resp >= 300)) result = (int)resp;
    else if (code == CURLE_FILESIZE_EXCEEDED && has_status && (resp < 200 || resp >= 300)) result = (int)resp;
    else if (transfer->oversized || code == CURLE_FILESIZE_EXCEEDED) result = WS_FEED_SIZE;
    else if (code == CURLE_OPERATION_TIMEDOUT) result = WS_FEED_TIMED_OUT;
    else if (code == CURLE_PEER_FAILED_VERIFICATION) result = WS_FEED_CERTIFICATE;
    else if (code == CURLE_OK && curl_easy_getinfo(easy, CURLINFO_RESPONSE_CODE, &status) == CURLE_OK)
        result = (int)status;
    else if (transfer->blocked) result = WS_FEED_ADDRESS;
cleanup:
    curl_easy_cleanup(easy);
    curl_slist_free_all(headers);
    return result;
}
