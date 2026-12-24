/* No instruments in this test. /dev/null stands in for the control surface,
 * /dev/zero stands in for an unrelated MIDI endpoint. */
#include <alsa/asoundlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
static int panel,other;
int snd_rawmidi_open(snd_rawmidi_t **i,snd_rawmidi_t **o,const char *name,int mode) {
    (void)mode;
    int *p=strcmp(name,"panel")==0 ? &panel : &other;
    *p=open(p==&panel ? "/dev/null":"/dev/zero",O_RDWR);
    if(i)*i=(void*)p;
    if(o)*o=(void*)p;
    return 0;
}
int snd_rawmidi_poll_descriptors(snd_rawmidi_t *h,struct pollfd *p,unsigned n) {
    (void)n;
    p->fd=*(int*)(void*)h;
    return 1;
}
int snd_rawmidi_close(snd_rawmidi_t *h) {return close(*(int*)(void*)h);}
ssize_t snd_rawmidi_write(snd_rawmidi_t *h,const void *b,size_t n) {
    (void)h; (void)b;
    if (!n) {errno=EAGAIN;return -EAGAIN;}
    return n==4?3:(ssize_t)n;
}
ssize_t snd_rawmidi_read(snd_rawmidi_t *h,void *b,size_t n) {
    (void)h; (void)n;
    memcpy(b,"\xb0\x10\x39",3);return 3;
}
ssize_t snd_rawmidi_tread(snd_rawmidi_t *h,struct timespec *t,void *b,size_t n) {
    (void)h;(void)t;(void)n;
    memcpy(b,"\x99\x25\x40",3);return 3;
}
