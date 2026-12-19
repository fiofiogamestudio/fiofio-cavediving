"""Exercise real DXR pipes using 22 tiny triangles, never the game or cave."""
from contextlib import contextmanager
from pathlib import Path
from struct import pack, unpack
from subprocess import Popen, PIPE, CREATE_NO_WINDOW
from time import perf_counter, sleep

HERE = Path(__file__).resolve().parent
SHORT = HERE / "short" / "BelowLight.exe"  # /DBELOW_STALL_MS=2500
DEFAULT = HERE / "BelowLight.exe"
TIMEOUT = 1460
W, H = 128, 64

def send(p, data):
    p.stdin.write(data)
    p.stdin.flush()

def word(p):
    return unpack("<I", p.stdout.read(4))[0]

def expect(p, code):
    start = perf_counter()
    result = p.wait(timeout=8)
    delay = perf_counter() - start
    assert result == code, (result, code)
    if code == TIMEOUT:
        assert 1.9 < delay < 4.5, delay
    print(f"  exit={code}, wait={delay:.3f}s", flush=True)

@contextmanager
def worker(label, binary=SHORT):
    print(label, flush=True)
    # Limit read-ahead. A 128 KiB Python buffer could swallow the whole result.
    with Popen([str(binary)], stdin=PIPE, stdout=PIPE, bufsize=4096,
               creationflags=CREATE_NO_WINDOW) as p:
        try:
            hello = unpack("<5I", p.stdout.read(20))
            assert hello[0] == 0x41584c42, hello
            yield p
        finally:
            if p.poll() is None:
                p.kill()

def sizes(p):
    send(p, pack("<2I", W, H))
    assert word(p) == 0x314b4f
    send(p, bytes([255])*(256*256*4))

def scene(p, gradual=False):
    sizes(p)
    send(p, b"VO7C")
    for slab in range(22):
        z = -1 - slab / 10.
        data = pack("<3I", 1, 3, 3)
        data += pack("<9f", -1., -1., z, 1., -1., z, 0., 1., z)
        data += pack("<3f", 0., 0., 1.) * 3 + bytes([140]) * 24
        data += pack("<5I", 0, 1, 2, 0, 0)
        send(p, data)
        if gradual:
            sleep(.16)
    assert word(p) == 22

def frame(p):
    cam = [0,0,0,1.5, 1,0,0,.75, 0,1,0,2, 0,0,-1,0,
           0,0,0,0, 0,0,-1,0, 0,0,0,1, 0,0,-1,1]
    send(p, pack("<I32f", 1, *cam))
    assert (word(p), word(p)) == (22, 22)

with worker("No dimensions after greeting") as p:
    expect(p, TIMEOUT)
with worker("Geometry interrupted while reading the first slab") as p:
    sizes(p)
    send(p, b"VO7C" + pack("<3I", 1, 3, 3) + bytes(5))
    expect(p, TIMEOUT)
with worker("Gradual 3.52 s scene transfer, idle 3.3 s, valid frame, idle 3.3 s, quit") as p:
    scene(p, gradual=True)
    sleep(3.3)
    assert p.poll() is None
    frame(p)
    assert len(p.stdout.read(24*W*H + 262144)) == 24*W*H + 262144
    sleep(3.3)
    assert p.poll() is None
    send(p, bytes(4))
    expect(p, 0)
with worker("Partial command") as p:
    scene(p)
    send(p, b"\x01")
    expect(p, TIMEOUT)
with worker("Partial camera packet after frame command") as p:
    scene(p)
    send(p, pack("<I", 1) + bytes(17))
    expect(p, TIMEOUT)
with worker("Reader stops consuming frame data") as p:
    scene(p)
    frame(p)
    expect(p, TIMEOUT)
with worker("Production build, slow handshake, then normal quit", DEFAULT) as p:
    sleep(3.3)
    assert p.poll() is None
    scene(p)
    send(p, bytes(4))
    expect(p, 0)
print("PASS", flush=True)
