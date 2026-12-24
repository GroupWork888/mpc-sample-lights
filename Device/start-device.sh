# Run only after user confirmation that the current sampler session can close.
d=/run/mpcv-light
test ! -e "$d"
for unit in mpcv-light.service mpcv-light-recover.timer mpcv-light-start.service;do
    test "$(systemctl show -p ActiveState --value "$unit")" = inactive
done
mkdir -m 700 "$d"
cd "$d"
cat > src.tar
test "$(sha256sum src.tar|cut -d' ' -f1)" = 1e3b70ea1099823dd72893e0f41c6b77d66c2050833e9270b37634f2fd658dbc
tar xf src.tar reader panel.so
rm src.tar
test "$(sha256sum panel.so|cut -d' ' -f1)" = 45faf6707d51da133f93f046b9fe3ab00485fe6484a9eb4fb2d3c6e58cf09a55
test "$(sha256sum reader|cut -d' ' -f1)" = 042f936fefd7527baffd3f771c80a65839b24846e9d19323c5f702672719a687
cat > launch <<'SCRIPT'
#!/bin/sh
set -eu
# Match the stock stack and allocator. Use the installed stock executable.
ulimit -S -s 1024
export MALLOC_ARENA_MAX=1
export MPC_SURFACE_RING=/run/mpcv-light/ring
export LD_PRELOAD=/run/mpcv-light/panel.so
exec "/usr/bin/MPC Sample"
SCRIPT
cat > recover <<'SCRIPT'
#!/bin/sh
set -eu
cd /run/mpcv-light
if test -f healthy; then exit 0; fi
systemctl stop mpcv-light.service || :
systemctl start ac50.service
SCRIPT
cat > start <<'SCRIPT'
#!/bin/sh
set -eu
d=/run/mpcv-light
cd "$d"
systemctl is-active --quiet mpcv-light-recover.timer
test "$(systemctl show -p MainPID --value ac50)" = "$1"
systemctl stop ac50
test "$(systemctl show -p ActiveState --value ac50)" = inactive
systemd-run --unit=mpcv-light --collect --service-type=exec /bin/sh "$d/launch"
healthy(){
  p=$(systemctl show -p MainPID --value mpcv-light)
  test "$p" -gt 1 || return 1
  test "$(readlink "/proc/$p/exe")" = '/usr/bin/MPC Sample' || return 1
  test "$(grep -c "Owner PID *: $p$" /proc/asound/Surface/midi0)" = 2 || return 1
  for z in p c;do grep -q 'state: RUNNING' "/proc/asound/I2S/pcm0$z/sub0/status" || return 1;done
  ./reader ring "$p" 0 | grep -q '^panel=3 in=[0-9]* out=[1-9][0-9]* losses=0/0$' || return 1
}
for i in $(seq 1 27);do
    sleep 1
    if healthy;then
        sleep 2
        if healthy;then
            echo "$p" > healthy
            systemctl stop mpcv-light-recover.timer || :
            ./reader ring "$p" 0
            exit 0
        fi
    fi
done
exit 1
SCRIPT
for f in launch start recover; do sh -n "$f"; done
systemd-run --unit=mpcv-light-recover --collect --on-active=48s --timer-property=AccuracySec=1s /bin/sh "$d/recover"
systemctl is-active --quiet mpcv-light-recover.timer
systemd-run --unit=mpcv-light-start --collect /bin/sh "$d/start" "$pid"
