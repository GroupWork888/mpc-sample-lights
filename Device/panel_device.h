/* Resolve ALSA's named control surface once, before the sampler opens MIDI.
 * The external MIDI UART can enumerate first. Never fall back to card 0. */
#pragma once
#include <unistd.h>
#include <stdio.h>
#include <string.h>

static int first_line_is(const char *path,const char *expected) {
    FILE *file=fopen(path,"r");
    if (!file) return 0;
    char buf[64];
    int match=fgets(buf,sizeof(buf),file) && strcmp(buf,expected)==0;
    fclose(file);
    return match;
}

static int panel_device(const char *alias,char *device,size_t capacity) {
    char link[16],file[256];
    ssize_t n=readlink(alias,link,sizeof(link));
    if (n<5 || n>6 || memcmp(link,"card",4)!=0) return 0;
    link[n]=0;
    if (strspn(link+4,"0123456789")!=(size_t)n-4 || (n>5 && link[4]=='0')) return 0;
    if (snprintf(file,sizeof(file),"%s/midi0",alias)>=(int)sizeof(file) ||
        !first_line_is(file,"Control Surface\n")) return 0;
    if (snprintf(file,sizeof(file),"%s/id",alias)>=(int)sizeof(file) ||
        !first_line_is(file,"Surface\n")) return 0;
    int used=snprintf(device,capacity,"/dev/snd/midiC%sD0",link+4);
    return used>0 && (size_t)used<capacity;
}
