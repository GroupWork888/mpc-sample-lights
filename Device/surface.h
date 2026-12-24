/* Single panel, separate hardware input and LED output. Only the sampler writes.
 * A late reader starts with the latest complete history available for LEDs.
 * All memory is allocated, prefaulted and locked before audio starts. */
#pragma once
#include <stdatomic.h>
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <string.h>
#define CAP (1u<<19)
#define LIMIT 4096u
#define VERSION 0x53524631u
_Static_assert(ATOMIC_LONG_LOCK_FREE==2 && ATOMIC_INT_LOCK_FREE==2 && ATOMIC_CHAR_LOCK_FREE==2 &&
               ATOMIC_POINTER_LOCK_FREE==2, "native atomics only");
typedef struct {
    _Alignas(64) atomic_flag busy;
    _Atomic unsigned loss;
    _Atomic unsigned long sent;
    _Alignas(64) _Atomic unsigned char bytes[CAP];
} Direction;
typedef struct {
    _Atomic unsigned version;
    int owner;
    _Atomic unsigned present;
    Direction in, out;
} Surface;

/* Single attempt, never wait for a second producer or the Mac. Skip telemetry
 * on oversize or overlap, leaving the real I/O result unchanged. */
static inline void mirror(Direction *d, const unsigned char *p, size_t count) {
    if (!count) return;
    if (count > LIMIT || atomic_flag_test_and_set_explicit(&d->busy, memory_order_acquire)) {
        atomic_fetch_add_explicit(&d->loss,1,memory_order_relaxed);
        return;
    }
    unsigned long start=atomic_load_explicit(&d->sent,memory_order_relaxed);
    for (size_t i=0; i<count; i++)
        atomic_store_explicit(&d->bytes[(start+i)&(CAP-1)],p[i],memory_order_relaxed);
    atomic_store_explicit(&d->sent,start+count,memory_order_release);
    atomic_flag_clear_explicit(&d->busy,memory_order_release);
}
static inline int copyout(Direction *d, unsigned long *cursor, unsigned char *b, unsigned max) {
    unsigned long end=atomic_load_explicit(&d->sent,memory_order_acquire);
    if (atomic_load(&d->loss) || end-*cursor>CAP-LIMIT) return -1;
    size_t n=end-*cursor;
    if (n>max) n=max;
    for (size_t i=0;i<n;i++)
        b[i]=atomic_load_explicit(&d->bytes[(*cursor+i)&(CAP-1)],memory_order_relaxed);
    atomic_thread_fence(memory_order_seq_cst);
    if (atomic_load(&d->sent)-*cursor>CAP-LIMIT) return -1;
    *cursor+=n;
    return (int)n;
}
