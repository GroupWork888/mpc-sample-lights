# Read only the MPC Sample LCD on the supported stock sampler, over USB.
# The Mac sends the pinned, standalone reader on stdin. No service restart.
set -eu
umask 077
case "$duration" in 3|live) ;; *) exit 2 ;; esac
test "$(uname -m)" = aarch64
test "$(cat /sys/kernel/config/usb_gadget/ac50/idProduct)" = 0x205c
test "$(cat /sys/kernel/config/usb_gadget/ac50/idVendor)" = 0x09e8
test "$(sha256sum '/usr/bin/MPC Sample'|cut -d' ' -f1)" = 473fb7260e597e61cc55d9d30595eb9d9aa1304ff1b88960e633ad19457dc91a
test "$(systemctl is-active sample-base || :)" = inactive
if systemctl is-active --quiet mpcv-light.service; then
    pid=$(systemctl show -p MainPID --value mpcv-light.service)
    test "$(cat /run/mpcv-light/healthy)" = "$pid"
else
    pid=$(systemctl show -p MainPID --value ac50.service)
fi
test "$pid" -gt 1
test "$(readlink /proc/$pid/exe)" = '/usr/bin/MPC Sample'
test "$(cat /sys/class/drm/card0-SPI-1/status)" = connected
test -c /dev/dri/card0
grep -q ' /run tmpfs ' /proc/mounts
test "$(df -k /run|awk 'END{print $4}')" -gt 4096
t=$(mktemp /run/lights-lcd.XXXXXX)
trap 'rm -f "$t"' EXIT
cat > "$t"
test "$(sha256sum "$t"|cut -d' ' -f1)" = cc89426d7384f7bff826e885ae261a4286330d64a135a34c56f2b6929306889b
chmod 700 "$t"
taskset -c 0 "$t" "$duration" "$pid"
