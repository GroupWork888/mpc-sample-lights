set -eu
test "$(cat /sys/kernel/config/usb_gadget/ac50/idProduct)" = 0x205c
test "$(cat /sys/kernel/config/usb_gadget/ac50/idVendor)" = 0x09e8
grep -q ' /run tmpfs ' /proc/mounts
test "$(df -k /run | awk 'END{print $4}')" -gt 65536
test "$(sha256sum '/usr/bin/MPC Sample' | cut -d ' ' -f1)" = 473fb7260e597e61cc55d9d30595eb9d9aa1304ff1b88960e633ad19457dc91a
test "$(sha256sum /usr/lib/libasound.so.2 | cut -d ' ' -f1)" = 7ce0b4d7e8631b6aef2a856a4b9c18c34f45e29705a825bb59d9e0e4334635c6
test "$(sha256sum /usr/bin/launch-ac50 | cut -d ' ' -f1)" = 84c7078365e86d5dc422d26249401fb81461af1343510eecdb14ea8d20f33523
test "$(cat /proc/asound/I2S/id)" = I2S
test "$(cat /proc/asound/Surface/id)" = Surface
panel_card=$(readlink /proc/asound/Surface)
case "$panel_card" in card[0-9]|card[1-9][0-9]) ;; *) exit 1;; esac
test -c "/dev/snd/midiC${panel_card#card}D0"
test "$(head -n 1 /proc/asound/Surface/midi0)" = 'Control Surface'
test "$(systemctl is-active sample-base || :)" = inactive
test "$(systemctl is-active ac50)" = active
pid=$(systemctl show -p MainPID --value ac50)
test "$pid" -gt 1
test "$(readlink /proc/$pid/exe)" = '/usr/bin/MPC Sample'
test "$(grep -c "Owner PID *: $pid$" /proc/asound/Surface/midi0)" = 2
test "$(grep -h '^TracerPid:' /proc/$pid/task/*/status | awk '$2!=0{n++}END{print n+0}')" = 0
for card in p c; do grep -q 'state: RUNNING' "/proc/asound/I2S/pcm0$card/sub0/status"; done
umask 077
