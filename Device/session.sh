# One USB session for inspection, optional one-shot consent and read-only streaming.
# On EOF before confirmation, exit without creating anything on the sampler.
set -eu
problem=UNSUPPORTED
trap 'echo "SETUP_$problem"' EXIT
d=/run/mpcv-light
identity() {
test "$(uname -m)" = aarch64
# @identity
}
idle() {
for unit in mpcv-light-start.service mpcv-light-recover.timer mpcv-light-recover.service; do
    test "$(systemctl show -p ActiveState --value "$unit")" = inactive
done
}
stock() {
test ! -e "$d"
test ! -L "$d"
test "$(systemctl show -p ActiveState --value mpcv-light.service)" = inactive
test "$(systemctl is-active ac50)" = active
# @stock
}
live() {
test "$(systemctl is-active ac50 || :)" = inactive
test "$(systemctl is-active mpcv-light.service)" = active
p=$(systemctl show -p MainPID --value mpcv-light.service)
test "$p" -gt 1
test "$(cat "$d/healthy")" = "$p"
test "$(sha256sum "$d/panel.so" | cut -d' ' -f1)" = 45faf6707d51da133f93f046b9fe3ab00485fe6484a9eb4fb2d3c6e58cf09a55
test "$(sha256sum "$d/reader" | cut -d' ' -f1)" = 042f936fefd7527baffd3f771c80a65839b24846e9d19323c5f702672719a687
test "$(readlink /proc/$p/exe)" = '/usr/bin/MPC Sample'
for z in p c; do grep -q 'state: RUNNING' "/proc/asound/I2S/pcm0$z/sub0/status"; done
"$d/reader" "$d/ring" "$p" 0 | grep -q '^panel=3 in=[0-9]* out=[1-9][0-9]* losses=0/0$'
}
launch() {
# @launch
}
identity
problem=BUSY
idle
if systemctl is-active --quiet mpcv-light.service; then
    live
    echo SETUP_REUSE
else
    stock
    original=$pid
    echo SETUP_STOCK
    if test "$intent" = inspect; then trap - EXIT; exit 0; fi
    test "$intent" = connect
    IFS= read -r reply
    test "$reply" = SAVED-AND-STOPPED
    identity
    idle
    stock
    test "$pid" = "$original"
    problem=RECOVERY
    launch
    echo SETUP_STARTING
    for i in $(seq 1 55); do
        sleep 1
        if test -s "$d/healthy" && ! systemctl is-active --quiet mpcv-light-start.service; then break; fi
        if test "$i" -gt 3 && ! systemctl is-active --quiet mpcv-light-recover.timer && test ! -s "$d/healthy"; then break; fi
    done
    if test ! -s "$d/healthy" && systemctl is-active --quiet ac50; then problem=RESTORED; exit 1; fi
    idle
    live
fi
trap - EXIT
if test "$intent" = inspect; then exit 0; fi
test "$intent" = connect
duration=live
