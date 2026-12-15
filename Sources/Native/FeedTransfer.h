#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct WSFeedTransfer WSFeedTransfer;

WSFeedTransfer *ws_feed_create(void);
void ws_feed_cancel(WSFeedTransfer *transfer);
void ws_feed_destroy(WSFeedTransfer *transfer);

// Returns HTTP status or a WSFeedError. Execute once, off the main thread.
typedef enum {
    WS_FEED_FAILED = -1, WS_FEED_ADDRESS = -2, WS_FEED_SIZE = -3,
    WS_FEED_TIMED_OUT = -4, WS_FEED_CANCELLED = -5, WS_FEED_CERTIFICATE = -6
} WSFeedError;
int ws_feed_get(WSFeedTransfer *transfer, const char *url, const char *agent,
                const char *etag, const char *last_modified, long redirect_timeout_ms);
const uint8_t *ws_feed_data(const WSFeedTransfer *transfer);
size_t ws_feed_length(const WSFeedTransfer *transfer);
const char *ws_feed_etag(const WSFeedTransfer *transfer);
const char *ws_feed_modified(const WSFeedTransfer *transfer);
const char *ws_feed_retry_after(const WSFeedTransfer *transfer);

// Takes a network-order binary address, as supplied by the kernel.
bool ws_feed_public_address(const void *address, size_t length);
