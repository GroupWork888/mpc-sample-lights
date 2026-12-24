#include <alsa/asoundlib.h>
#include <sys/mman.h>
#include <errno.h>
#include <time.h>
#include <assert.h>
#include <unistd.h>
#include <fcntl.h>
#include "surface.h"
static unsigned long ns(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return t.tv_sec*1000000000UL+t.tv_nsec; }
int main(int argc,char **argv){
    assert(argc==2);
    int fd=open(argv[1],O_RDONLY);
    assert(fd>=0);
    Surface *s=mmap(NULL,sizeof(Surface),PROT_READ,MAP_SHARED,fd,0);
    assert(s!=MAP_FAILED && s->version==VERSION && s->owner==getpid());
    snd_rawmidi_t *i,*o,*foreign;
    assert(!snd_rawmidi_open(&i,&o,"panel",0));
    assert(s->present==3);
    assert(!snd_rawmidi_open(NULL,&foreign,"external",0));
    unsigned char led[192]={176,53,1,9},b[256];
    assert(snd_rawmidi_write(o,led,0)==-EAGAIN && errno==EAGAIN);
    assert(snd_rawmidi_write(foreign,led,3)==3);
    assert(s->out.sent==0 && snd_rawmidi_write(o,led,4)==3 && s->out.sent==3);
    struct timespec t={0};
    assert(snd_rawmidi_read(i,b,sizeof(b))==3 && b[1]==16);
    assert(snd_rawmidi_tread(i,&t,b,sizeof(b))==3 && b[1]==37);
    unsigned long a=0,c=0;
    assert(copyout(&s->in,&a,b,256)==6 && !memcmp(b,"\xb0\x10\x39\x99\x25\x40",6));
    assert(copyout(&s->out,&c,b,256)==3 && !memcmp(b,led,3));
    unsigned long begin=ns();
    for(int j=0;j<100000;j++) assert(snd_rawmidi_write(o,led,192)==192);
    printf("Fixture mean, 192 bytes: %lu ns\n",(ns()-begin)/100000);
    assert(copyout(&s->out,&c,b,256)<0);
    c=s->out.sent-192;
    assert(copyout(&s->out,&c,b,256)==192 && !memcmp(b,led,192));
    assert(!s->out.loss && !s->in.loss);
    assert(snd_rawmidi_close(i)==0 && s->present==0);
    assert(snd_rawmidi_close(foreign)==0);
    puts("ALSA return codes, short writes, device isolation, input, overflow, wrap and close OK");
    return 0;
}
