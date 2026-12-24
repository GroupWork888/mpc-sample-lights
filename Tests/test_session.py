"""Exercise the setup dialogue locally. No networking, services or hardware."""
from pathlib import Path
from subprocess import run, PIPE
from tempfile import TemporaryDirectory
from hashlib import sha256
import sys
import tarfile

resources = Path(sys.argv[1])
data = (resources/'Lights.tar').read_bytes()
with tarfile.open(resources/'Lights.tar') as archive:
    assert archive.getnames() == ['reader','panel.so']
    assert all(x.isfile() and x.mode==0o700 for x in archive)
script = (resources/'Session.sh').read_text()
assert sha256(data).hexdigest() in script
for source in (script, (resources/'listen.sh').read_text()):
    assert '/proc/asound/card' not in source
    assert '/proc/asound/Surface/midi0' in source
assert '/proc/asound/I2S/' in script
assert 'Control Surface' in script and '/dev/snd/midiC' in script
assert script.index('systemd-run --unit=mpcv-light-recover ') < script.index('systemd-run --unit=mpcv-light-start ')
assert script.index('systemctl is-active --quiet mpcv-light-recover.timer') < script.index('systemctl stop ac50')
# Take just the consent/state machine from the real program. Never run the
# launch function or any of its service code in a local test.
flow = script.split('\n}\nidentity\nproblem=BUSY\n',1)[1]
assert 'systemd-run' not in flow and '/run/' not in flow
mock = r"""
set -eu
intent=$1
mode=$2
d=.
problem=UNSUPPORTED
trap 'echo "SETUP_$problem"' EXIT
checks=0
identity() {
    checks=$((checks+1))
    test "$mode" != unsupported
}
idle() { test "$mode" != busy; }
stock() {
    pid=41
    if test "$mode" = changed && test "$checks" = 2; then pid=42; fi
}
live() { test "$mode" != broken; }
launch() {
    cat > received
    test "$(shasum -a 256 received | cut -d' ' -f1)" = @digest
    echo LAUNCH
    if test "$mode" != recovery; then echo 42 > healthy; fi
}
sleep() { :; }
systemctl() {
    case "$*" in
        'is-active --quiet mpcv-light.service') test "$mode" = reuse || test "$mode" = broken;;
        'is-active --quiet ac50') test "$mode" = recovery;;
        *) return 1;;
    esac
}
identity
problem=BUSY
""".replace('@digest',sha256(data).hexdigest())
def test(mode, body, expected, ok=False, intent="connect"):
    with TemporaryDirectory() as tmp:
        p=run(['/bin/sh','-c',mock+flow,'usb-test',intent,mode],cwd=tmp,
              input=body,stdout=PIPE,stderr=PIPE,timeout=5)
        assert (p.returncode==0)==ok, (mode,p.returncode,p.stderr)
        assert p.stdout.decode().splitlines()==expected,(mode,p.stdout,p.stderr)
        assert (Path(tmp)/'received').exists()==('LAUNCH' in expected or mode=='truncated')
confirm=b'SAVED-AND-STOPPED\n'
approved=confirm+data
test("stock",approved,["SETUP_STOCK"],True,"inspect")
test("reuse",b'',["SETUP_REUSE"],True)
test("stock",b'',["SETUP_STOCK","SETUP_BUSY"])
test("stock",b'cancel\n'+data,["SETUP_STOCK","SETUP_BUSY"])
test("stock",approved,["SETUP_STOCK","LAUNCH","SETUP_STARTING"],True)
test("busy",approved,["SETUP_BUSY"])
test("broken",approved,["SETUP_BUSY"])
test("unsupported",approved,["SETUP_UNSUPPORTED"])
test("changed",approved,["SETUP_STOCK","SETUP_BUSY"])
test("truncated",approved[:-10],["SETUP_STOCK","SETUP_RECOVERY"])
test("recovery",approved,["SETUP_STOCK","LAUNCH","SETUP_STARTING","SETUP_RESTORED"])
print("11 simulated USB session checks passed")
