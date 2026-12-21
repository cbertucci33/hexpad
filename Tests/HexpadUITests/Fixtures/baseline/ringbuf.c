#include <stdlib.h>
#include <string.h>

typedef struct {
    char *data;
    size_t capacity;
    size_t head;
    size_t size;
} RingBuffer;

RingBuffer *ringbuf_new(size_t capacity) {
    RingBuffer *buf = calloc(1, sizeof(RingBuffer));
    if (buf == NULL) {
        return NULL;
    }
    buf->data = calloc(capacity, sizeof(char));
    buf->capacity = capacity;
    return buf;
}

void ringbuf_free(RingBuffer *buf) {
    if (buf == NULL) return;
    free(buf->data);
    free(buf);
}
