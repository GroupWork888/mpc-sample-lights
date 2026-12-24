#!/bin/sh
# Runs in a disposable Linux ARM64 build container. Reserve stdout for the tar.
set -eu
export LC_ALL=C
mkdir /tmp/lights
cd /tmp/lights
cp /src/Device/*.c /src/Device/*.h /src/Tests/*.c .
CFLAGS="-O2 -std=gnu11 -Wall -Wextra -Werror -Wl,-z,now,-z,relro -mno-outline-atomics"
cc $CFLAGS -o test_panel_device test_panel_device.c
./test_panel_device >&2
cc $CFLAGS -shared -fPIC -o panel.so surface.c -lasound -ldl
cc $CFLAGS -o reader reader.c
cc $CFLAGS -shared -fPIC -o test.so -DFIXTURE surface.c -lasound -ldl
cc $CFLAGS -shared -fPIC -o fixture.so fixture.c
cc $CFLAGS -o validate validate.c -L. -l:fixture.so -Wl,-rpath,/tmp/lights
MPC_SURFACE_RING=$PWD/ring LD_PRELOAD=$PWD/test.so ./validate "$PWD/ring" >&2
cc -std=gnu11 -O2 -Wall -Wextra -Werror -I/usr/include/libdrm -Wl,-z,now,-z,relro -mno-outline-atomics lcd.c -ldrm -lz -o lcd-reader
strip reader panel.so lcd-reader
sha256sum reader panel.so lcd-reader >&2
tar cf - panel.so reader lcd-reader
