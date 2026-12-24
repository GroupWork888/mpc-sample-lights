#include <assert.h>
#include <sys/stat.h>
#include "panel_device.h"
static void put(const char *path,const char *text) {
    FILE *f=fopen(path,"w"); assert(f); fputs(text,f); fclose(f);
}
static void point(const char *name) {
    unlink("Surface");
    assert(symlink(name,"Surface")==0);
}
int main(void) {
    char path[64];
    assert(!panel_device("Surface",path,sizeof(path)));
    const char *ids[]={"card0","card1","card12"};
    for (int i=0;i<3;i++) {
        assert(mkdir(ids[i],0700)==0);
        point(ids[i]);
        put("Surface/id","MIDI\n"); put("Surface/midi0","External MIDI\n");
        assert(!panel_device("Surface",path,sizeof(path)));
        put("Surface/id","Surface\n");
        assert(!panel_device("Surface",path,sizeof(path)));
        put("Surface/midi0","Control Surface\n\nType: Legacy\n");
        assert(panel_device("Surface",path,sizeof(path)));
        char expected[64]; snprintf(expected,sizeof(expected),"/dev/snd/midiC%sD0",ids[i]+4);
        assert(!strcmp(path,expected));
        assert(!panel_device("Surface",path,4));
        put("Surface/id","MIDI\n");
        assert(!panel_device("Surface",path,sizeof(path)));
    }
    point("card0/"); assert(!panel_device("Surface",path,sizeof(path)));
    point("card99"); assert(!panel_device("Surface",path,sizeof(path)));
    puts("Surface resolution passed for card0, card1, card12, missing and unrelated MIDI devices");
}
