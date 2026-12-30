"""Exercise real shell logic against a temporary directory and dummy preferences."""
from pathlib import Path
import tempfile,subprocess
text=Path(__file__).with_name('MacControl.swift').read_text()
script=text.split('script = #"""')[1].split('"""#')[0]
subprocess.run(['/bin/bash','-n'],input=script,text=True,check=True)
script=script[:script.index('[ "$EUID"')] + '''
domains=(com.apple.locationd com.apple.locationd.notbackedup)
keys=(SimulatedLocationLatitude SimulatedLocationLongitude SimulatedLocationAccuracy)
pref() {
 f="$2.$3"
 case "$1" in
 read) if [ -e "$f" ]; then cat "$f"; elif [ -e deny ]; then echo 'permission denied' >&2; return 1; elif [ "$2" = com.apple.locationd ]; then echo "Error: Could not find key '$3' in domain '$2'." >&2; return 1; else echo "Error: Domain '$2' not found." >&2; return 1; fi;;
 write) echo "$5" >"$f";;
 delete) rm -f "$f";;
 esac
}
''' +script[script.index('missing()'):]
script=script[:script.index('reload()')] + '''
reload() { if [ -f reject ]; then rm reject; return 1; fi; return 0; }
''' +script[script.index('verify()'):]
assert not any(x in script for x in ['launchctl','killall','defaults','sudo','/private/var','osascript'])
with tempfile.TemporaryDirectory() as root:
    def run(*args,expect=0):
        r=subprocess.run(['/bin/bash','-p','-c',script,'test',*args],cwd=root,capture_output=True,text=True)
        assert r.returncode==expect,(r.stdout,r.stderr)
        return r.stdout.strip()
    first=Path(root)/'com.apple.locationd.SimulatedLocationLatitude'
    extra=Path(root)/'com.apple.locationd.notbackedup.SimulatedLocationLongitude'
    first.write_text('35.4\n')
    assert run('reset')=='EMPTY'
    (Path(root)/'deny').touch()
    run('set','1','2',expect=1)
    assert not (Path(root)/'original').exists()
    (Path(root)/'deny').unlink()
    assert run('set','-32.4','100.3')=='DONE'
    assert run('set','20.5','-78.4')=='DONE'
    assert extra.read_text().strip()=='-78.4'
    (Path(root)/'reject').touch()
    run('set','-1.0','-2.0',expect=1)
    assert extra.read_text().strip()=='-78.4'
    assert run('reset')=='DONE'
    assert first.read_text().strip()=='35.4' and not extra.exists()
    assert run('reset')=='EMPTY'
    print('PASS mock-only six preferences, repeated writes, restart failure rollback, restore')
