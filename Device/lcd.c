#include "display.h"
#include <arpa/inet.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <zlib.h>

// Small bounded stream. LCD1, big-endian byte count, one independent zlib
// frame of XRGB8888. A zero count is a heartbeat, never an empty display.
static uint8_t copy[2][BYTES], packed[BYTES+4096];
static uint64_t millis(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC,&t);
    return (uint64_t)t.tv_sec*1000+t.tv_nsec/1000000;
}
static int send_packet(uint32_t length) {
    uint32_t count=htonl(length);
    return fwrite("LCD1",1,4,stdout)==4 && fwrite(&count,1,4,stdout)==4 &&
        fwrite(packed,1,length,stdout)==length && fflush(stdout)==0;
}
static int run(Display *d,pid_t owner,int seconds) {
    const pid_t parent=getppid();
    uint64_t start=millis(), last=0, activity=start, check=0;
    unsigned ix=0, frames=0;
    do {
        uint64_t now=millis();
        if(now-check>=500) {
            if(getppid()!=parent || parent<2 || kill(owner,0)!=0) return 12;
            check=now;
        }
        int e=refresh(d);
        if(e) return e;
        memcpy(copy[ix],d->pixels,BYTES);
        if(!frames || memcmp(copy[ix],copy[ix^1],BYTES)!=0) {
            uLongf n=sizeof(packed);
            if(compress2(packed,&n,copy[ix],BYTES,Z_BEST_SPEED)!=Z_OK) return 10;
            if(!send_packet(n)) return 11;
            ix^=1; frames++; last=activity=now;
        } else if(now-last>=750) {
            if(!send_packet(0)) return 11;
            last=now;
        }
        // Poll at 16 Hz while moving, 8 Hz after a second of stillness.
        // Never try to catch up on frames after waiting for the USB consumer.
        int delay=(now-activity<1000?62:125)-(int)(millis()-now);
        usleep((delay>10 ? delay:10)*1000);
    } while(!seconds || millis()-start < (unsigned)seconds*1000);
    return 0;
}
int main(int argc,char **argv) {
    if(argc!=3) return 20;
    int sec=strcmp(argv[1],"live")==0 ? 0 : strcmp(argv[1],"3")==0 ? 3 : -1;
    char *end=NULL;
    long pid=strtol(argv[2],&end,10);
    if(sec<0 || !end || *end || pid<2 || pid>0x7fffffff) return 20;
    signal(SIGPIPE,SIG_DFL);
    errno=0;
    if(nice(10)==-1 && errno) return 21;
    Display d;
    int e=open_display(&d);
    if(!e) e=run(&d,(pid_t)pid,sec);
    close_display(&d);
    return e;
}
