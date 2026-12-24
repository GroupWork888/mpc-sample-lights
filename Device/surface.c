/* Temporary development instrumentation for one launch of Akai's stock AC50 app.
 * Public ALSA raw MIDI only. No PCM calls, patching, trace stops, or callbacks
 * into the UI. Confirm the physical device at open, not on each MIDI event. */
#define _GNU_SOURCE
#include <alsa/asoundlib.h>
#include <dlfcn.h>
#include <sys/stat.h>
#include <sys/mman.h>
#include <errno.h>
#include <unistd.h>
#include <fcntl.h>
#include "surface.h"
#define ALSA_FN(x) static __typeof__(&snd_rawmidi_##x) real_##x
ALSA_FN(open); ALSA_FN(close); ALSA_FN(tread); ALSA_FN(read); ALSA_FN(write);
static Surface *s;
static _Atomic(snd_rawmidi_t*) hw_in,hw_out;
static dev_t panel;
#ifndef FIXTURE
#include "panel_device.h"
#endif
static void init_alsa(void) __attribute__((constructor));
static void init_alsa(void) {
    /* This observer belongs only to the sampler. Never propagate to child apps. */
    unsetenv("LD_PRELOAD");
    real_open=dlsym(RTLD_NEXT,"snd_rawmidi_open");
    real_close=dlsym(RTLD_NEXT,"snd_rawmidi_close");
    real_tread=dlsym(RTLD_NEXT,"snd_rawmidi_tread");
    real_read=dlsym(RTLD_NEXT,"snd_rawmidi_read");
    real_write=dlsym(RTLD_NEXT,"snd_rawmidi_write");
    if (!real_open||!real_close||!real_tread||!real_read||!real_write) _exit(126);
#ifndef FIXTURE
    struct stat self,stock;
    if (stat("/proc/self/exe",&self)||stat("/usr/bin/MPC Sample",&stock)||
        self.st_dev!=stock.st_dev||self.st_ino!=stock.st_ino) return;
    char device[64];
    if (!panel_device("/proc/asound/Surface",device,sizeof(device))) return;
#else
    const char *device="/dev/null";
#endif
    struct stat st;
    if (stat(device,&st)||!S_ISCHR(st.st_mode)) return;
    panel=st.st_rdev;
    const char *file=getenv("MPC_SURFACE_RING");
    if (!file) return;
    int fd=open(file,O_RDWR|O_NOFOLLOW|O_CREAT|O_EXCL|O_CLOEXEC,0600);
    unsetenv("MPC_SURFACE_RING");
    if (fd<0) return;
    if (ftruncate(fd,sizeof(Surface))<0) {close(fd);return;}
    Surface *map=mmap(NULL,sizeof(Surface),PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
    close(fd);
    if (map==MAP_FAILED) return;
    if (mlock(map,sizeof(Surface))) {munmap(map,sizeof(Surface));return;}
    memset(map,0,sizeof(*map));
    map->owner=getpid();
    atomic_store(&map->version,VERSION);
    s=map;
}
static int is_panel(snd_rawmidi_t *h) {
    struct pollfd p; struct stat st;
    return h && snd_rawmidi_poll_descriptors(h,&p,1)==1 && fstat(p.fd,&st)==0 &&
           S_ISCHR(st.st_mode) && st.st_rdev==panel;
}
int snd_rawmidi_open(snd_rawmidi_t **in,snd_rawmidi_t **out,const char *name,int mode) {
    int ret=real_open(in,out,name,mode), saved=errno;
    if (ret>=0 && s) {
        if (in && is_panel(*in)) { atomic_store(&hw_in,*in); atomic_fetch_or(&s->present,1u); }
        if (out && is_panel(*out)) { atomic_store(&hw_out,*out); atomic_fetch_or(&s->present,2u); }
    }
    errno=saved;
    return ret;
}
int snd_rawmidi_close(snd_rawmidi_t *h) {
    if (s && h) {
        snd_rawmidi_t *a=h,*b=h;
        if (atomic_compare_exchange_strong(&hw_in,&a,NULL)) atomic_fetch_and(&s->present,~1u);
        if (atomic_compare_exchange_strong(&hw_out,&b,NULL)) atomic_fetch_and(&s->present,~2u);
    }
    return real_close(h);
}
ssize_t snd_rawmidi_write(snd_rawmidi_t *h,const void *buf,size_t n) {
    ssize_t r=real_write(h,buf,n);
    if (r>0 && h==atomic_load_explicit(&hw_out,memory_order_relaxed))
        mirror(&s->out,buf,(size_t)r);
    return r;
}
ssize_t snd_rawmidi_tread(snd_rawmidi_t *h,struct timespec *ts,void *buf,size_t n) {
    ssize_t r=real_tread(h,ts,buf,n);
    if (r>0 && h==atomic_load_explicit(&hw_in,memory_order_relaxed))
        mirror(&s->in,buf,(size_t)r);
    return r;
}
ssize_t snd_rawmidi_read(snd_rawmidi_t *h,void *buf,size_t n) {
    ssize_t r=real_read(h,buf,n);
    if (r>0 && h==atomic_load_explicit(&hw_in,memory_order_relaxed))
        mirror(&s->in,buf,(size_t)r);
    return r;
}
