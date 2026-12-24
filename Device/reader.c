/* AC50 engineering reader. Read-only. Disconnecting can only block this
 * process. It is never on the sampler's critical path. */
#define _GNU_SOURCE
#include "surface.h"
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <fcntl.h>
#include <time.h>
#include <errno.h>
#include <signal.h>
#include <limits.h>
#include <sys/mman.h>
#include <sys/stat.h>
static long ms(void) {
    struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);
    return t.tv_sec*1000+t.tv_nsec/1000000;
}
static int drain(Direction *d, unsigned long *offset,const char *tag) {
    unsigned char data[1024];
    static const char hd[]="0123456789abcdef";
    char msg[2*sizeof(data)+1];
    int total=0,n;
    do {
        n=copyout(d,offset,data,sizeof(data)); if (n<0) return -1;
        for (int i=0;i<n;i++) {
            msg[i*2]=hd[data[i]>>4]; msg[i*2+1]=hd[data[i]&15];
        }
        msg[2*n]=0;
        if(n && printf("%s %s\n",tag,msg)<0) return -1;
        total+=n;
    } while(n==(int)sizeof(data) && total<65536);
    return total;
}
/* Only this low-priority reader inspects audio health, once a second. */
static int health(char *out) {
    const char *paths[]={"/proc/asound/I2S/pcm0p/sub0/status","/proc/asound/I2S/pcm0c/sub0/status","/proc/asound/Surface/midi0"};
    for(int i=0;i<3;i++){
        FILE *f=fopen(paths[i],"r");
        if (!f) return 0;
        char line[160];
        int found=0,running=0;
        while(fgets(line,sizeof(line),f)) {
            if (strstr(line,"state: RUNNING")) running=1;
            if (strstr(line,i==2?"Overruns":"trigger_time")) {
                memcpy(out+160*i,line,strlen(line)+1);
                found=1;
            }
        }
        fclose(f);
        if (!found || (i<2&&!running)) return 0;
    }
    return 1;
}
int main(int argc,char **argv) {
    if (argc!=4) return 2;
    char *end=NULL;
    errno=0;
    long owner=strtol(argv[2],&end,10);
    if (errno || *end || owner<2 || owner>INT_MAX) return 3;
    const int live=strcmp(argv[3],"live")==0;
    long secs=0;
    if (!live) {
        secs=strtol(argv[3],&end,10);
        if (errno || end==argv[3] || *end || secs<0 || secs>300) return 3;
    }
    const pid_t session=getppid();
    signal(SIGPIPE,SIG_DFL);
    int fd=open(argv[1],O_NOFOLLOW|O_RDONLY|O_CLOEXEC);
    struct stat st;
    if (fd<0 || fstat(fd,&st)||st.st_size!=sizeof(Surface)||!S_ISREG(st.st_mode)) return 4;
    Surface *s=mmap(NULL,sizeof(Surface),PROT_READ,MAP_SHARED,fd,0);
    close(fd);
    if (s==MAP_FAILED || atomic_load(&s->version)!=VERSION || s->owner!=owner) return 5;
    if (!live && !secs) {
        printf("panel=%u in=%lu out=%lu losses=%u/%u\n",atomic_load(&s->present),
            atomic_load(&s->in.sent),atomic_load(&s->out.sent),atomic_load(&s->in.loss),atomic_load(&s->out.loss));
        return 0;
    }
    if (atomic_load(&s->present)!=3u) return 6;
    unsigned long in=atomic_load(&s->in.sent),out=atomic_load(&s->out.sent);
    out=out>CAP/2 ? out-CAP/2:0;
    char original[480]={0},now[480]={0};
    if(!health(original)) return 9;
    long start=ms(),beat=start,check=start;
    puts("PANEL_READY");
    do {
        if (atomic_load(&s->present)!=3u || drain(&s->out,&out,"LED")<0 ||
            drain(&s->in,&in,"KEY")<0) return 7;
        if(ms()-check>=1000) {
            // Live mode follows the SSH session, never a wall-clock deadline.
            if (getppid()!=session || kill((pid_t)owner,0)!=0) return 11;
            check=ms();memset(now,0,sizeof(now));
            if (!health(now)||memcmp(original,now,sizeof(now))!=0) {
                puts("PANEL_AUDIO_CHANGED");return 10;
            }
        }
        if (ms()-beat>=500) {beat=ms();puts("PANEL_IDLE");}
        if(fflush(stdout)) return 8;
        usleep(12000);
    } while(live || ms()-start<secs*1000L);
    puts("PANEL_CLEAN");
    return fflush(stdout)!=0;
}
