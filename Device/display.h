#pragma once
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>
#include <sys/mman.h>
#include <drm_fourcc.h>
#include <xf86drm.h>
#include <xf86drmMode.h>

enum { W=320, H=240, BYTES=W*H*4 };
typedef struct {
    int fd;
    uint32_t crtc, id, handle;
    const uint8_t *pixels;
} Display;
static void release_fb(Display *d) {
    if(d->pixels) munmap((void *)d->pixels,BYTES);
    if(d->handle) {
        struct drm_gem_close c={.handle=d->handle};
        drmIoctl(d->fd, DRM_IOCTL_GEM_CLOSE, &c);
    }
    d->id=d->handle=0;
    d->pixels=NULL;
}
static void close_display(Display *d) {
    release_fb(d);
    if(d->fd>=0) close(d->fd);
    d->fd=-1;
}
static int open_display(Display *d) {
    *d=(Display){.fd=open("/dev/dri/card0",O_RDONLY|O_CLOEXEC)};
    if(d->fd<0) return 1;
    drmModeRes *res=drmModeGetResources(d->fd);
    if(!res) return 2;
    if(res->count_crtcs==1) d->crtc=res->crtcs[0];
    drmModeFreeResources(res);
    return d->crtc==0 ? 3 : 0;
}
// Only read the active linear 320x240 XR24 scanout. Never select a display,
// change modes, map writable pages, or touch the sampler's address space.
static int refresh(Display *d) {
    drmModeCrtc *crtc=drmModeGetCrtc(d->fd,d->crtc);
    if(!crtc) return 4;
    uint32_t id=(crtc->mode_valid && crtc->width==W && crtc->height==H && !crtc->x && !crtc->y) ? crtc->buffer_id:0;
    drmModeFreeCrtc(crtc);
    if(!id) return 5;
    if(d->id==id && d->pixels) return 0;
    release_fb(d);
    drmModeFB2 *f=drmModeGetFB2(d->fd,id);
    if(!f) return 6;
    int valid=f->pixel_format==DRM_FORMAT_XRGB8888 && f->width==W && f->height==H &&
        !f->offsets[0] && f->pitches[0]==W*4 && f->modifier==DRM_FORMAT_MOD_LINEAR &&
        !f->handles[1] && !f->handles[2] && !f->handles[3];
    d->handle=f->handles[0];
    drmModeFreeFB2(f);
    if(!valid || !d->handle) return 7;
    struct drm_mode_map_dumb map={.handle=d->handle};
    if(drmIoctl(d->fd,DRM_IOCTL_MODE_MAP_DUMB,&map)!=0) return 8;
    const void *p=mmap(NULL,BYTES,PROT_READ,MAP_SHARED,d->fd,map.offset);
    if(p==MAP_FAILED) return 9;
    d->id=id;
    d->pixels=p;
    return 0;
}
