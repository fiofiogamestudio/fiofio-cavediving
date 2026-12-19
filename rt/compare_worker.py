"""Verify release input checks and binary-equivalent valid light and camera data."""
from pathlib import Path
from hashlib import sha256
import subprocess as sp
from struct import pack,unpack
import sys
from threading import Timer
sys.path.insert(0,str(Path(__file__).resolve().parent))
from check_wire_guard import WIRE, words, valid, scene, setup, send, word, read, slab

HERE=Path(__file__).resolve().parent
BEFORE=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else HERE.parent/'BelowLight.exe'
AFTER=Path(sys.argv[2]).resolve() if len(sys.argv)>2 else HERE/'BelowLight.exe'

def field(data,offset,x):
    return data[:offset]+words(x)+data[offset+4:]

def poke(binary,label,stage,offset,bits,expected):
    with sp.Popen([str(binary)],stdin=sp.PIPE,stdout=sp.PIPE,creationflags=sp.CREATE_NO_WINDOW) as p:
        timer=Timer(30,p.kill)
        timer.start()
        try:
            if stage=='geometry':
                assert unpack('<5I',read(p,20))[0]==0x41584c42
                send(p,words(128,64))
                assert word(p)==0x314b4f
                send(p,field(scene,262144+4+12+offset,bits)+words(0))
            else:
                setup(p)
                if stage=='guide':
                    send(p,words(2))
                    assert word(p)==WIRE
                    send(p,field(valid,offset,bits)+words(0))
                elif stage=='camera':
                    # Only mutate the otherwise unused power field. Geometry
                    # and traversal directions stay finite on the old helper.
                    cam=[0,0,0,1.5, 1,0,0,.75, 0,1,0,2, 0,0,-1,0,
                         0,0,0,0, 0,0,-1,0, 0,0,0,1, 0,0,-1,1]
                    send(p,words(1)+field(pack('<32f',*cam),offset,bits)+words(0))
                else:
                    raise ValueError(stage)
            out=p.stdout.read()
            status=p.wait(timeout=12)
            print(label,stage,offset,hex(bits),'exit',status,'returned bytes',len(out),'prefix',out[:8].hex(),flush=True)
            if expected is not None:
                assert status==expected and not out
        finally:
            timer.cancel()
            if p.poll() is None:p.kill()
            timer.join()

def bad(binary,label,strict):
    for stage,offset in [('guide',12),('geometry',0),('geometry',36),('camera',19*4)]:
        poke(binary,label,stage,offset,0x7fc00000,(3 if stage=='camera' else 5) if strict else None)
def run(binary,width,height):
    plane=[-2,-2,-3, 4,-2,-3, 4,3,-3, -2,3,-3]
    floor=[-2,-.85,0, 4,-.85,0, 4,-.85,-3, -2,-.85,-3]
    side=[-1.15,-2,0, -1.15,-2,-3, -1.15,3,-3, -1.15,3,0]
    def quad(vertices,normal):
        return (words(1,4,6)+pack('<12f',*vertices)+pack('<3f',*normal)*4+
                bytes([195,174,34,255])*4+bytes(16)+words(0,1,2,0,2,3,0,0))
    room=(b'VO7C'+quad(plane,(0,0,1))+quad(floor,(0,1,0))+
          quad(side,(1,0,0))+slab(-50)*19)
    r=.00221
    guide=(words(2,4,6)+pack('<12f',-r,-1,-1.25,r,-1,-1.25,r,1,-1.25,-r,1,-1.25)+
           words(0,1,2,0,2,3)+words(3,0)+
           pack('<9f',-.057,0,-1.25,.03,-.035,-1.25,.03,.035,-1.25))
    cookie=bytes([241,225,198,255])*65536
    scale=3 if width>=512 else 2
    spp,bounces=(32,3) if scale==3 else (8,1)
    values={}
    with sp.Popen([str(binary)],stdin=sp.PIPE,stdout=sp.PIPE,creationflags=sp.CREATE_NO_WINDOW) as p:
        timer=Timer(50,p.kill)
        timer.start()
        try:
            assert unpack('<5I',read(p,20))[0]==0x41584c42
            send(p,words(width,height))
            assert word(p)==0x314b4f
            send(p,cookie+room)
            assert word(p)==22
            send(p,words(2))
            assert word(p)==WIRE
            send(p,guide)
            assert word(p)==3
            for mode in (0,1,2):
                cam=(.05,-.12,0,.72*width/height,1,0,0,.72,0,1,0,mode,0,0,-1,.01,
                     .29,-.19,-.24,1,0,0,-1,423+mode,-.37,.13,-.13,spp,0,0,-1,bounces)
                send(p,words(1)+pack('<32f',*cam))
                hdr=read(p,8)
                assert unpack('<II',hdr)==(9,5)
                gi=read(p,8*width*height)
                beam=read(p,262144)
                direct=read(p,4*scale*scale*width*height)
                assert any(gi[6::8]) or any(gi[7::8])
                if mode==2:
                    assert not any(direct[0::4]) and not any(direct[1::4])
                    assert not any(any(gi[i::8]) for i in range(6))
                else:
                    assert any(any(gi[i::8]) for i in range(6))
                    for ch in (0,1):
                        assert any(0<c<255 for c in direct[ch::4])
                values[mode]=(hdr,gi,beam,direct)
            send(p,words(0))
            assert p.wait(timeout=8)==0
        finally:
            timer.cancel()
            if p.poll() is None:p.kill()
            timer.join()
    return values

if __name__=="__main__":
    for exe in (BEFORE,AFTER):
        print('SHA256',sha256(exe.read_bytes()).hexdigest(),flush=True)
    bad(BEFORE,"before",False)
    bad(AFTER,"after",True)
    for stage,offset in [('guide',16),('geometry',4),('geometry',44),('camera',19*4)]:
        poke(AFTER,'negative-infinity',stage,offset,0xff800000,3 if stage=='camera' else 5)
    for w,h in ((320,184),(512,288)):
        before=run(BEFORE,w,h)
        after=run(AFTER,w,h)
        for mode in before:
            names=('header','GI','water','direct')
            for key,x,y in zip(names,before[mode],after[mode]):
                assert x==y,(w,h,mode,key)
            payload=b''.join(before[mode])
            print('%dx%d mode %d header/GI/water/direct bytes %s equal, SHA256 %s'%(
               w,h,mode,[len(a) for a in before[mode]],sha256(payload).hexdigest()),flush=True)
    print('PASS all six frame buffers matched byte for byte')

