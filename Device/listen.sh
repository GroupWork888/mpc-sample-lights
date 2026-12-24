# Listen to the separate developer session. Never start/stop the sampler here.
set -eu
d=/run/mpcv-light
test "$(cat /sys/kernel/config/usb_gadget/ac50/idProduct)" = 0x205c
test "$(cat /sys/kernel/config/usb_gadget/ac50/idVendor)" = 0x09e8
test "$(sha256sum "$d/reader" | cut -d' ' -f1)" = 042f936fefd7527baffd3f771c80a65839b24846e9d19323c5f702672719a687
pid=$(systemctl show -p MainPID --value mpcv-light.service)
test "$pid" -gt 1
test "$(readlink "/proc/$pid/exe")" = '/usr/bin/MPC Sample'
test "$(grep -c "Owner PID *: $pid$" /proc/asound/Surface/midi0)" = 2
case "$duration" in 3|10|60|180|300|live) ;; *) exit 3;; esac
exec taskset -c 0 "$d/reader" "$d/ring" "$pid" "$duration"
