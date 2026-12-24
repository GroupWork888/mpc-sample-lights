"""Build-time only. Bundle the two tested binaries, never the diagnostic archive."""
from hashlib import sha256
from pathlib import Path
from io import BytesIO
import sys
import tarfile

src = Path(__file__).resolve().parent.parent / "Device"
out = Path(sys.argv[1])
def verified(path, digest):
    b = path.read_bytes()
    if sha256(b).hexdigest() != digest:
        raise SystemExit("Unexpected input " + path.name)
    return b

payload = out / 'Lights.tar'
with tarfile.open(payload,'w',format=tarfile.USTAR_FORMAT) as tar:
    for name,digest in [
        ('reader','042f936fefd7527baffd3f771c80a65839b24846e9d19323c5f702672719a687'),
        ('panel.so','45faf6707d51da133f93f046b9fe3ab00485fe6484a9eb4fb2d3c6e58cf09a55')]:
        b = verified(Path(sys.argv[2])/name,digest)
        entry = tarfile.TarInfo(name)
        entry.size,entry.mode = len(b),0o700
        tar.addfile(entry,BytesIO(b))
digest = sha256(payload.read_bytes()).hexdigest()
checks = verified(src/'check-device.sh','b63baba000dff5b6b7f273db7eb860aebd13a49fe35b7cec591407caf353c689').decode()
launch = verified(src/'start-device.sh','cef6177cd7cb2d4415f8afad9f3899b5d293896ba35fd95bede7e3dcdb54fab3').decode()
# Reuse the tested launch sequence, changing only the hash of the smaller archive.
launch = launch.replace('1e3b70ea1099823dd72893e0f41c6b77d66c2050833e9270b37634f2fd658dbc',digest)
identity, stock = checks.split('test "$(systemctl is-active ac50)" = active\n')
body = (src/'session.sh').read_text()
body = body.replace('# @identity',identity.rstrip()).replace('# @stock',stock.rstrip()).replace('# @launch',launch.rstrip())
(out/'Session.sh').write_text(body)
print('Session.sh',sha256(body.encode()).hexdigest(),'Lights.tar',digest)

(out/'lcd-reader').write_bytes(verified(Path(sys.argv[2])/'lcd-reader', 'cc89426d7384f7bff826e885ae261a4286330d64a135a34c56f2b6929306889b'))
for name in ('listen.sh','lcd.sh'):
    (out/name).write_bytes((src/name).read_bytes())
