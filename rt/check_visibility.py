"""V44 DXR test using six visible triangles. Requires numpy and Windows DXR 1.1.

    python check_visibility.py [path/to/BelowLight.exe] [path/to/game/beam.bin]

The CPU reference uses rectangular plane intersections only. A second reference
integrates a uniform emitting disk analytically, without the GPU sample pattern.
"""
from hashlib import sha256
from math import cos, sin, pi, sqrt
from pathlib import Path
from struct import pack, unpack
from subprocess import Popen, PIPE, CREATE_NO_WINDOW
import sys
import numpy as np

here = Path(__file__).resolve().parent
exe = Path(sys.argv[1]).resolve() if len(sys.argv)>1 else here/'BelowLight.exe'
beam = Path(sys.argv[2]) if len(sys.argv)>2 else here.parent/'game/beam.bin'
if not beam.exists() and len(sys.argv)<=2:
    beam = here.parents[2]/'output/Below/game/beam.bin'
cookie = beam.read_bytes()
assert len(cookie) == 256*256*4

# Positive axial depth is distance along -Z. Nonzero low and high depth bytes.
# The vertical stop spans the whole camera height. The small asymmetric stop
# lies outside the camera but intercepts the outer part of the lamp flood.
wall = (3.140625, -1.57, 4.63, -2.11, 2.35)
stop = (1.0859375, -.04, .045, -.88, .83)
wing = (1.0859375, 2.015, 2.49, .135, .45)
key, fill = (.327, -.055), (-.371, .074)
th, tv = .55, .31

def quad(rect):
    z,x0,x1,y0,y1 = rect
    vertices = [x0,y0,-z, x1,y0,-z, x1,y1,-z, x0,y1,-z]
    return (pack('<3I12f',1,4,6,*vertices) + pack('<3f',0,0,1)*4 +
            bytes([144])*32 + pack('<8I',0,1,2,0,2,3,0,0))

# VO7C expects 22 slabs. A remote pad lies outside the loaded cell radius.
scene = b'VO7C'+quad(wall)+quad(stop)+quad(wing)+quad((1,50,51,0,1))*19

def between(a,lo,hi):
    return (a>=lo)&(a<=hi)

def water_ref(source,roll,aux=False):
    # Lamp-space projection. Row 0 is negative lamp Y, unlike camera row 0.
    q = (np.arange(256)+.5)/128-1
    slope = .88*q/(1-.836*np.abs(q)) if aux else .36*q/(1-.887*np.abs(q))
    sx, sy = np.meshgrid(slope,slope)
    sx, sy = cos(roll)*sx-sin(roll)*sy, sin(roll)*sx+cos(roll)*sy
    result = np.full((256,256),15.)
    for z,x0,x1,y0,y1 in (wall,stop,wing):
        x,y = source[0]+z*sx,source[1]+z*sy
        hit = between(x,x0,x1)&between(y,y0,y1)&(z*z*(1+sx*sx+sy*sy)<121)
        result[hit] = np.minimum(result[hit],z)
    return result,sx,sy

def disk_cdf(x):
    # Area to the left of a vertical chord of a uniform unit disk / pi.
    v = np.clip(x,-1,1)
    return .5+(np.arcsin(v)+v*np.sqrt(1-v*v))/pi

def offsets(count,roll,old=False):
    if old:
        return np.array([sqrt((.375+k*.8125)%1)*np.cos(2.39996323*k+.345+roll)
                         for k in range(count)])
    if count==64:
        return np.array([sqrt((j+.5)/16)*np.cos(roll+.1472621556+j*.97080551936+k*pi/2)
                         for j in [15,11,4,0,1,2,3,5,6,7,8,9,10,12,13,14] for k in range(4)])
    return np.array([r*np.cos(roll+np.deg2rad(a)+k*pi/2)
                     for r,a in zip([.90,.47,.40,.88],[22.5,67.5,15,75])
                     for k in range(4)])[:count]

def slope_test(count):
    # Sweep all orientations at 0.1 degree intervals. The extremum of a
    # step minus the continuous CDF is at one of its two endpoints. Early
    # exit shrinks support to the span of the pilot.
    angles=np.arange(3600)*pi/1800
    def evaluate(old):
        samples=offsets(count,angles,old).T
        bounds=samples[:,:(8 if count==64 and not old else 4)]
        proj=np.clip(samples,bounds.min(axis=1)[:,None],bounds.max(axis=1)[:,None])
        area=disk_cdf(np.sort(proj,axis=1))
        steps=np.rint(255*np.arange(count+1)/count)/255.
        return np.maximum(abs(area-steps[:-1]),abs(area-steps[1:])).max(axis=1)
    before,after=evaluate(True),evaluate(False)
    print(f'{count} rays, 3600 angles, worst absolute disk-area errors before/after')
    for deg in (0,15,22.5,30,45,60,67.5,75,90):
        i=int(deg*10)
        print(f'  {deg:4} deg {before[i]:.5f} / {after[i]:.5f}')
    print(f'  worst {before.max():.5f} / {after.max():.5f}')
    assert after.max() < (.18 if count==8 else .14)
    assert np.max(abs(after-np.roll(after,900)))<1e-10

def aperture_ref(x,depth,source,radius,count,roll):
    # Intersect each ray analytically at the vertical stop. For the whole
    # camera height, every ray crosses within its Y span and misses the wing.
    t = stop[0]/wall[0]
    center = (1-t)*source[0]+t*x
    radius_proj = (1-t)*radius
    left = (stop[1]-center)/radius_proj
    right = (stop[2]-center)/radius_proj
    ideal = 1-(disk_cdf(right)-disk_cdf(left))
    blocked = between(offsets(count,roll)[:,None],left,right)
    n=8 if count==64 else 4
    start=blocked[:n].sum(axis=0)
    centre=(left<=0)&(right>=0)
    stop_dark=(start==n)&(centre if count==64 else True)
    stop_lit=(start==0)&(~centre if count==64 else True)
    discrete=np.where(stop_dark,0.,np.where(stop_lit,1.,1-blocked.mean(axis=0)))
    def mask(a):
        return np.where(depth==wall[0],a,(depth==stop[0]).astype(float))
    return np.rint(mask(discrete)*255).astype(np.uint8),mask(ideal)

def depth_ref(w,h,roll):
    u = th*((np.arange(w)+.5)*2/w-1)
    v = tv*((np.arange(h)+.5)*2/h-1)
    slope = (cos(roll)*u+sin(roll)*v[:,None]).ravel()
    x = slope*wall[0]
    depth = np.where(between(x,wall[1],wall[2]),wall[0],0.)
    depth[between(slope*stop[0],stop[1],stop[2])] = stop[0]
    return x,depth

def check(w,h,pair=False):
    scale = 3 if w>=512 else 2
    nx,ny = w*scale,h*scale
    count = 64 if scale==3 else 8
    print(f'{scale}x  GI {w}x{h}  direct {nx}x{ny}  aperture {count} taps',flush=True)
    with Popen([str(exe)],stdin=PIPE,stdout=PIPE,creationflags=CREATE_NO_WINDOW) as p:
        def send(data):
            p.stdin.write(data)
            p.stdin.flush()
        def read(n):
            data = p.stdout.read(n)
            assert len(data)==n,(len(data),n,p.poll())
            return data
        try:
            magic,vendor,device,tier,sm = unpack('<5I',read(20))
            assert magic==0x41584c42
            print(f'GPU {vendor:04X}:{device:04X} tier={tier} SM={sm:X}')
            send(pack('<2I',w|(0x80000000 if pair else 0),h))
            assert unpack('<I',read(4))[0]==(0x324b4f if pair else 0x314b4f)
            send(cookie+scene)
            assert unpack('<I',read(4))[0]==22
            cases = [('spot',key,fill,0,0),('swapped flood',fill,key,1,0),('off',key,fill,2,0)]
            if h<100:
                cases=[('roll '+str(a),key,fill,0,a) for a in (15,22.5,30,45,60,67.5,75,90)]
            for label,bulb,lamp,mode,deg in cases:
                roll=deg*pi/180
                cam = [0,0,0,th, cos(roll),sin(roll),0,tv, -sin(roll),cos(roll),0,mode, 0,0,-1,0,
                       *bulb,0,1, 0,0,-1,0, *lamp,0,1, 0,0,-1,1]
                send(pack('<I32f',1,*cam))
                assert unpack('<2I',read(8))==(6,3)
                gi = np.frombuffer(read(8*w*h),'<f2').reshape(h,w,4)
                if pair:
                    wb=np.frombuffer(read(262144),'<f2').reshape(256,256,2)
                    water=wb[:,:,0]
                    aux,_,_=water_ref(lamp,roll,True)
                    assert (abs(wb[:,:,1]-aux)<=np.spacing(aux.astype(np.float16))).all()
                else:water = np.frombuffer(read(262144),'<f4').reshape(256,256)
                direct = np.frombuffer(read(4*nx*ny),'u1').reshape(ny,nx,4)
                assert np.isfinite(gi).all() and np.isfinite(water).all()
                _,gz = depth_ref(w,h,roll)
                # GI stores f32tof16, which may truncate just below an exactly
                # representable plane after a float32 ray/triangle intersection.
                # Accept one FP16 spacing there only. BA below must be exact.
                gi_error = abs(gi[:,:,3].ravel()-gz)
                assert (gi_error<=np.spacing(gz.astype(np.float16))).all()
                assert not gi[:,:,3].ravel()[gz==0].any()
                x,z = depth_ref(nx,ny,roll)
                ba = direct[:,:,2].astype(np.uint16)+256*direct[:,:,3].astype(np.uint16)
                assert (ba.ravel()==z*4096).all()
                ref,sx,sy = water_ref(bulb,roll)
                err = abs(water-ref).max()
                far = (sx>np.tan(np.deg2rad(55)))&(ref==wing[0])
                print(f'  {label}: BA exact {ba.size}, GI depth max error {gi_error.max():.5g} m, '
                      f'water max error {err:.3g} m, >55deg wing {far.sum()}')
                if pair:assert (abs(water-ref)<=np.spacing(ref.astype(np.float16))).all()
                else:assert err<.000005
                if bulb==key: assert far.sum()>10
                if mode==2:
                    assert not direct[:,:,:2].any() and not gi[:,:,:3].any()
                    continue
                for c,(src,r) in enumerate([(bulb,.014),(lamp,.034)]):
                    exp,ideal = aperture_ref(x,z,src,r,count,roll)
                    got = direct[:,:,c].ravel()
                    bad = np.count_nonzero(got!=exp)
                    transition = (ideal>0)&(ideal<1)
                    partial = np.count_nonzero((got>0)&(got<255))
                    soft_err = abs(got/255.-ideal)[transition]
                    print(f'    {"RG"[c]} exact sample mismatches {bad}, partial pixels {partial}, '
                          f'continuous disk penumbra MAE {soft_err.mean():.5f} max {soft_err.max():.5f}')
                    if bad:
                        # On rolled frames one projected tap can straddle the
                        # boundary within float32 intersection precision.
                        # Never waive an unmatched receiver away from that edge.
                        idx = np.flatnonzero(got!=exp)
                        t = stop[0]/wall[0]
                        taps = src[0]+r*offsets(count,roll)[:,None]
                        hit = (1.-t)*taps+t*x[idx]
                        gap = np.minimum(abs(hit-stop[1]),abs(hit-stop[2])).min(axis=0)
                        print(f'      edge ambiguity: {bad} pixels, gap {gap.max():.4g} m')
                        assert deg and bad<=2 and gap.max()<1e-7
                        assert max(abs(got[idx].astype(float)-exp[idx]))<=np.ceil(255/count)
                    assert partial>0
                    assert (got[ideal==1]==255).all()
                    assert (got[ideal==0]==0).all()
                    assert ((ideal==0)&(z>0)).any() and (ideal==1).any()
                    assert soft_err.mean()<.10 and soft_err.max()<.18
            send(bytes(4))
            assert p.wait(timeout=10)==0
        finally:
            if p.poll() is None: p.kill()

if __name__=='__main__':
    print('worker SHA256',sha256(exe.read_bytes()).hexdigest())
    print('VO7C',len(scene),'bytes, 3 active quads')
    slope_test(8)
    slope_test(64)
    check(320,184)
    check(512,288)
    check(128,64)
    check(512,16)
    check(320,184,True)
    check(512,288,True)
    print('PASS: key, fill, switched lamps, dark mode, depth, 256x256 wide field.')
