"""Exercise command 2 with synthetic geometry. Windows + DXR, Python stdlib only.
Normal BelowLight.exe beside this script. Rebuild the same sources under
short/ with CL=/DBELOW_STALL_MS=2500. Use a fresh process per trial.
"""
from hashlib import sha256
from pathlib import Path
import subprocess as sp
from struct import pack, unpack
from threading import Timer, Event
from time import perf_counter, sleep

HERE = Path(__file__).resolve().parent
RELEASE = HERE/'BelowLight.exe'
SHORT = HERE/'short'/'BelowLight.exe'
W, H = 128, 64
TIMEOUT = 1460
BAD_INPUT = 5
WIRE = 0x31524957
def words(*q):
    return pack('<%dI' % len(q), *q)

def triangle(z):
    return pack('<9f', -1,-1,z, 1,-1,z, 0,1,z)

def slab(z):
    return (words(1,3,3)+triangle(z)+pack('<3f',0,0,1)*3+
            bytes([140])*24+words(0,1,2,0,0))

scene = bytes([255])*262144+b'VO7C'+b''.join(slab(-1-i/10.) for i in range(22))
one = words(3,0)+triangle(-.75)
two = words(3,3)+triangle(-.5)+words(0,1,2)
valid = words(2)+one+two

def require(ok, info):
    if not ok:
        raise AssertionError(info)

def send(p, data):
    p.stdin.write(data)
    p.stdin.flush()

def read(p, n):
    v = p.stdout.read(n)
    require(len(v)==n, ('partial response',len(v),n,p.poll()))
    return v

def word(p):
    return unpack('<I',read(p,4))[0]

def setup(p):
    require(unpack('<5I',read(p,20))[0]==0x41584c42,'greeting')
    send(p,words(W,H))
    require(word(p)==0x314b4f,'dimensions')
    send(p,scene)
    require(word(p)==22,'slabs')

def frame(p,tris,parts):
    v = [0,0,0,1.5, 1,0,0,.75, 0,1,0,2, 0,0,-1,0,
         0,0,0,0, 0,0,-1,0, 0,0,0,1, 0,0,-1,1]
    send(p,pack('<I32f',1,*v))
    reply = (word(p),word(p))
    require(reply==(tris,parts),(reply,tris,parts))
    read(p,24*W*H+262144)

def trial(binary, case, data, code, action):
    with sp.Popen([str(binary)], stdin=sp.PIPE, stdout=sp.PIPE, bufsize=4096,
                  creationflags=sp.CREATE_NO_WINDOW) as p:
        # This guard is for the test harness, independent of the worker's
        # watchdog. It covers greeting, writes, acknowledgements and frame I/O.
        deadline = Event()
        def limit():
            if p.poll() is None:
                deadline.set()
                p.kill()
        timer = Timer(50,limit)
        timer.start()
        try:
            setup(p)
            if action in ('second-after-frame','slow'):
                frame(p,22,22)
            send(p,words(2))
            require(word(p)==WIRE,'expected WIR1')
            started=perf_counter()
            if action=='slow':
                # Transfer takes >2.5 seconds but no individual stall does.
                for i in range(0,len(data),10):
                    send(p,data[i:i+10])
                    sleep(.32)
            elif data:
                send(p,data)
            if action=='eof':
                p.stdin.close()
            elif action in ('second','second-after-frame','slow'):
                require(word(p)==2,'triangle count')
                if action=='slow':
                    sleep(3.1)
                    require(p.poll() is None,'idle worker timed out after guide')
                    frame(p,24,24)
                    send(p,words(0))
                else:
                    if action=='second-after-frame':
                        frame(p,24,24)
                    # Deliberately withhold second payload. A duplicate must
                    # reject the command itself without even sending WIR1.
                    started=perf_counter()
                    send(p,words(2))
            status=p.wait(timeout=18)
            elapsed=perf_counter()-started
            require(status==code, ('exit',status,'expected',code))
            extra=p.stdout.read()
            require(not extra,('unexpected response',repr(extra[:12])))
            if code==TIMEOUT:
                require(elapsed>1.9,('too early',elapsed))
            print('PASS',case,'exit=%d elapsed=%.3fs'%(status,elapsed),flush=True)
        finally:
            timer.cancel()
            if p.poll() is None:
                p.kill()
            timer.join()
            if deadline.is_set():
                raise TimeoutError('test harness ceiling, stage exceeded 50 s')

def main():
    for binary in (RELEASE,SHORT):
        print(binary.relative_to(HERE),sha256(binary.read_bytes()).hexdigest(),flush=True)
    tests = [
        (RELEASE,'eof-mid-vertices',valid[:20],5,'eof'),
        (RELEASE,'eof-mid-indices',valid[:-2],5,'eof'),
        (RELEASE,'zero-pieces',words(0),5,'reject'),
        (RELEASE,'oversized-pieces',words(10001),5,'reject'),
        (RELEASE,'empty-piece',words(1,0,0),5,'reject'),
        (RELEASE,'unindexed-count',words(1,4,0),5,'reject'),
        (RELEASE,'index-triples',words(1,3,4),5,'reject'),
        (RELEASE,'oversized-vertices',words(1,2000001,3),5,'reject'),
        (RELEASE,'oversized-indices',words(1,3,12000003),5,'reject'),
        (RELEASE,'local-index-out-of-range',valid[:-4]+words(3),5,'reject'),
        (RELEASE,'coordinate-limit',valid[:12]+pack('<f',10000.)+valid[16:],5,'reject'),
        (RELEASE,'infinite-coordinate',valid[:12]+pack('<f',float('inf'))+valid[16:],5,'reject'),
        (RELEASE,'NaN-coordinate',valid[:12]+pack('<f',float('nan'))+valid[16:],5,'reject'),
        (RELEASE,'duplicate-command',valid,5,'second'),
        (RELEASE,'duplicate-after-frames',valid,5,'second-after-frame'),
        (SHORT,'stall-after-WIR1',b'',TIMEOUT,'stall'),
        (SHORT,'stall-partial-piece-header',valid[:10],TIMEOUT,'stall'),
        (SHORT,'stall-partial-vertices',valid[:21],TIMEOUT,'stall'),
        (SHORT,'stall-second-piece-index',valid[:-2],TIMEOUT,'stall'),
        (SHORT,'gradual-transfer-idle-then-frame',valid,0,'slow')]
    failed=[]
    retries=0
    for args in tests:
        for attempt in range(2):
            try:
                trial(*args)
                break
            except Exception as exc:
                print('ATTEMPT',attempt+1,args[1],repr(exc),flush=True)
                if attempt==0 and isinstance(exc,(TimeoutError,sp.TimeoutExpired)):
                    retries+=1
                    continue
                failed.append(args[1])
                break
    print('cases=%d failed=%d timeout_retries=%d'%(len(tests),len(failed),retries),failed,flush=True)
    if failed:
        raise SystemExit(1)

if __name__=='__main__':
    main()

