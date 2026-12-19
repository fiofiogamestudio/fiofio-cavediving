"""Compare DXR shadows of a 4.42 mm guide with uniform-disk analytic transmission.
Usage: python rt/check_wire.py [rt/BelowLight.exe]
No Godot or cave data required; the scene consists of a near-facing wall and
a narrow ribbon. Its double-sided strip is an explicit geometric reference,
not a model of the final drawn rope. Beam checks use actual 256^2 directions.
"""
import collections
import hashlib
from math import sin,cos,radians
import numpy as np
from pathlib import Path
from struct import pack,unpack
import subprocess as sp
import sys,time

EXE=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else Path(__file__).with_name('BelowLight.exe')
ROOM=3.125
THICK=.00221
# A real light is laterally displaced. Use asymmetry to catch swapped masks.
A=.0204
B=-.0217
TAN=.275
def slab(x):
    return (pack('<III12f',1,4,6,x-2,-2,-ROOM,x+2,-2,-ROOM,x+2,2,-ROOM,x-2,2,-ROOM)+
            pack('<3f',0,0,1)*4+bytes([150])*32+pack('<8I',0,1,2,0,2,3,0,0))

SCENE=bytes([255])*262144+b'VO7C'+slab(0)+slab(50)*21

def cdf(x):
    x=np.clip(x,-1.,1.)
    return .5+(np.arcsin(x)+x*np.sqrt(1.-x*x))/np.pi

def check(w,h,d):
    k=3 if w>=512 else 2
    W,H=w*k,h*k
    angles=(0,17,39,68,90)
    with sp.Popen([str(EXE)],stdin=sp.PIPE,stdout=sp.PIPE,creationflags=sp.CREATE_NO_WINDOW) as p:
        def rd(n):
            x=p.stdout.read(n)
            assert len(x)==n,(n,len(x),p.poll())
            return x
        def push(data):
            p.stdin.write(data)
            p.stdin.flush()
        def word():
            return unpack('<I',rd(4))[0]
        def frame(angle,mode=0):
            a=radians(angle)
            x,y=cos(a),sin(a)
            packet=(0,0,0,TAN,x,y,0,TAN*h/w,-y,x,0,mode, 0,0,-1,0,
                    A,0,0,1,0,0,-1,1, B,0,0,1,0,0,-1,1)
            push(pack('<I32f',1,*packet))
            tris,parts=unpack('<2I',rd(8))
            assert tris and parts
            gi=np.frombuffer(rd(8*w*h),'<f2').reshape(h,w,4)
            water=np.frombuffer(rd(262144),'<f4').reshape(256,256)
            vis=np.frombuffer(rd(4*W*H),'u1').reshape(H,W,4)
            assert np.isfinite(gi).all() and np.isfinite(water).all()
            # Subpixel guide triangles must never replace a camera receiver.
            assert np.abs(gi[:,:,3].astype(float)-ROOM).max()<=np.spacing(np.float16(ROOM))
            assert (vis[:,:,2].astype(int)+vis[:,:,3].astype(int)*256==int(ROOM*4096)).all()
            return vis[:,:,:2], water
        try:
            hello=unpack('<5I',rd(20))
            assert hello[0]==0x41584c42
            push(pack('<II',w,h))
            assert word()==0x314b4f
            push(SCENE)
            assert word()==22
            ref,water=frame(0)
            assert (ref==255).all()
            push(pack('<I',2))
            assert word()==0x31524957
            # Indexed ribbon plus a distant nonindexed triangle.
            ribbon=pack('<III12f6I',2,4,6,-THICK,-2,-d,THICK,-2,-d,THICK,2,-d,-THICK,2,-d,0,1,2,0,2,3)
            push(ribbon+pack('<II9f',3,0,32,0,-2,33,0,-2,33,1,-2))
            assert word()==3
            results=collections.defaultdict(list)
            q=(np.arange(256)+.5)/128.-1.
            sx,sy=np.meshgrid(.36*q/(1-.82*np.abs(q)),.36*q/(1-.82*np.abs(q)))
            cover=0
            for angle in angles:
                vis,field=frame(angle)
                x,y=cos(radians(angle)),sin(radians(angle))
                beam_x=A+d*(x*sx-y*sy)
                beam_y=d*(y*sx+x*sy)
                covered=(np.abs(beam_x)<THICK)&(np.abs(beam_y)<2.)
                ambiguous=(np.abs(np.abs(beam_x)-THICK)<2.e-7)|(np.abs(np.abs(beam_y)-2)<2.e-7)
                assert np.all((np.abs(field-d)<2.e-6)[covered])
                assert not ((np.abs(field-d)<2.e-6)&~covered&~ambiguous).any()
                cover+=np.count_nonzero(covered)
                # Integrate the section of the emitter that the ribbon subtends
                # at each wall point. Angles roll the sensor and emitter basis.
                t=d/ROOM
                gx=(np.arange(W)+.5)/W*2-1.
                gy=(np.arange(H)+.5)/W*2-H/W
                wall_x=ROOM*TAN*(x*gx[None,:]+y*gy[:,None])
                for c,origin,r in [(0,A,.014),(1,B,.034)]:
                    center=(1.-t)*origin+t*wall_x
                    width=(1.-t)*r
                    ideal=cdf((THICK-center)/width)-cdf((-THICK-center)/width)
                    obs=1-vis[:,:,c].astype(float)/255.
                    support=ideal>0
                    assert (obs[~support]==0).all()
                    assert np.count_nonzero(obs)>0
                    if (ideal==1).any():
                        assert (obs[ideal==1]==1).all()
                    mae=np.abs(obs-ideal)[support].mean()
                    peak=np.abs(obs-ideal).max()
                    loss=np.abs((obs-ideal).sum()/ideal.sum())
                    missed=((obs==0)&(ideal>.02)).sum()/support.sum()
                    results[c].append([mae,peak,loss,missed])
            assert cover>0
            dark,_=frame(0,mode=2)
            assert not dark.any()
            for lamp in range(2):
                vals=np.array(results[lamp])
                print('w',W,'depth',d,'beam',cover,'lamp',lamp,'mean error %.4f peak %.4f energy bias <=%.4f missed %.4f'%(
                   vals[:,0].mean(),vals[:,1].max(),vals[:,2].max(),vals[:,3].mean()),flush=True)
                # Approximation envelope for the three reference sections
                # (mean error, peak error and weighted footprint integral).
                assert vals[:,0].mean() < (.03 if k==2 else .02)
                assert vals[:,1].max() < (.12 if k==2 else .08)
                assert vals[:,2].max() < (.055 if k==2 else .02)
                assert vals[:,3].mean() < (.025 if k==2 else .01)
            push(bytes(4))
            assert p.wait(timeout=8)==0
            return results
        finally:
            if p.poll() is None:p.kill()

def hidden():
    # A wide slab covers a wire exactly on its surface. Rays inside the
    # slab's penumbra that would hit the cord are already fully blocked.
    # Compositing independent shadow masks would incorrectly darken it.
    d=1.25
    x=.007
    w,h=320,48
    screen=(pack('<III12f',1,4,6,-x,-2,-d,x,-2,-d,x,2,-d,-x,2,-d)+
            pack('<3f',0,0,1)*4+bytes([150])*32+pack('<8I',0,1,2,0,2,3,0,0))
    with sp.Popen([str(EXE)],stdin=sp.PIPE,stdout=sp.PIPE,creationflags=sp.CREATE_NO_WINDOW) as p:
        def push(data):
            p.stdin.write(data)
            p.stdin.flush()
        def word():
            return unpack('<I',p.stdout.read(4))[0]
        def shot():
            packet=(0,0,0,TAN,1,0,0,TAN*h/w,0,1,0,0,0,0,-1,0,
                    A,0,0,1,0,0,-1,1, B,0,0,1,0,0,-1,1)
            push(pack('<I32f',1,*packet))
            assert word()>0 and word()>0
            gi=p.stdout.read(8*w*h)
            water=p.stdout.read(262144)
            vis=np.frombuffer(p.stdout.read(16*w*h),'u1').reshape(h*2,w*2,4)
            assert ((vis[:,:,:2]>0)&(vis[:,:,:2]<255)).any()
            return vis
        try:
            assert unpack('<5I',p.stdout.read(20))[0]==0x41584c42
            push(pack('<II',w,h))
            assert word()==0x314b4f
            push(bytes([255])*262144+b'VO7C'+slab(0)+screen+slab(50)*20)
            assert word()==22
            before=shot()
            push(pack('<I',2))
            assert word()==0x31524957
            push(pack('<III12f6I',1,4,6,-THICK,-2,-d,THICK,-2,-d,THICK,2,-d,-THICK,2,-d,0,1,2,0,2,3))
            assert word()==2
            after=shot()
            assert np.array_equal(before,after)
            print('Covered cord, partial rock shadows, unchanged samples',before.size//4)
            push(bytes(4))
            assert p.wait(timeout=8)==0
        finally:
            if p.poll() is None:p.kill()

if __name__=='__main__':
    print('worker SHA256',hashlib.sha256(EXE.read_bytes()).hexdigest(),flush=True)
    for w,h in [(320,48),(512,56)]:
        for d in [1.25,2.875]:
            check(w,h,d)
    hidden()
    print("PASS guide cast, both emitters, light cone, unchanged receiver depths, dark mode")

