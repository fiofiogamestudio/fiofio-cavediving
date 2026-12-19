"""Exercise the DXR server against a fixed, surveyed view; no game required."""
from pathlib import Path
import numpy as np,struct,subprocess,sys,time
from scipy.spatial.transform import Rotation
import os
exe=Path(sys.argv[1]).resolve()
width,height=320,184
if len(sys.argv)>2: width,height=map(int,sys.argv[2:4])
path=Path("game/cells.bin")
start=time.perf_counter()
proc=subprocess.Popen([str(exe)],stdin=subprocess.PIPE,stdout=subprocess.PIPE,creationflags=subprocess.CREATE_NO_WINDOW)
def u():
 b=proc.stdout.read(4)
 if len(b)!=4:raise RuntimeError("light worker stopped %s"%proc.poll())
 return struct.unpack('<I',b)[0]
def push(data):
 proc.stdin.write(data);proc.stdin.flush()
assert u()==0x41584c42
print('vendor, device, ray tier, shader model',u(),u(),u(),u(),flush=True)
push(struct.pack("<2I",width,height))
assert u()==0x314b4f
push(Path('game/beam.bin').read_bytes())
with path.open('rb') as f:
 while d:=f.read(1<<22):push(d)
print('cells',u(),'loaded',round(time.perf_counter()-start,3),'s',flush=True)
rows=np.loadtxt('review/camera.csv',skiprows=1,delimiter=',')
def trace(f,samples=8,bounce=1,mode=0):
 row=rows[f]
 center=row[3:6]
 x,y,z=Rotation.from_quat(row[6:10]).as_matrix().T
 start=center+.32*x-.21*y-.37*z
 def unit(x):return x/np.linalg.norm(x)
 axis=unit(-z-.155*x-.096*y)
 fill=center-.37*x+.13*y-.13*z
 video=unit(.09*x-.11*y-z)
 v=np.tan(np.radians(37))
 data=[*center,v*16/9,*x,v,*y,mode,*-z,.0,*start,1.,*axis,f,*fill,samples,*video,bounce]
 t=time.perf_counter()
 push(struct.pack('<I32f',1,*data))
 ct,cells=u(),u()
 if ct==0:raise RuntimeError(hex(cells))
 data=proc.stdout.read(8*width*height)
 beam=np.frombuffer(proc.stdout.read(262144),'<f4').reshape(256,256)
 scale=3 if width>=512 else 2
 vis=np.frombuffer(proc.stdout.read(4*scale*scale*width*height),'u1').reshape(height*scale,width*scale,4)
 z=(vis[:,:,2].astype('f')+256.*vis[:,:,3])/4096.
 assert np.all(z<=12.)
 if f==423 and samples==8 and bounce==1 and mode==0:
  print("direct",vis.shape,"valid",(z>0).mean(),"partial",((vis[:,:,0]>0)&(vis[:,:,0]<255)).mean(),"blocked",((vis[:,:,0]==0)&(z>0)).mean())
  assert np.count_nonzero((vis[:,:,0]>0)&(vis[:,:,0]<255))>100
  assert np.count_nonzero((vis[:,:,1]>0)&(vis[:,:,1]<255))>25
 if mode==2: assert not vis[:,:,:2].any()
 assert np.isfinite(beam).all() and beam.min()>0 and beam.max()<=15
 a=np.frombuffer(data,'<f2').reshape(height,width,4).astype('f')
 assert np.all(np.isfinite(a)) and np.all(a>=0)
 live=a[:,:,3]>0
 print('frame',f,'mode',mode,'spp',samples,'bounces',bounce,'ms',round(1000*(time.perf_counter()-t),2),'geometry',ct,cells,'coverage',round(live.mean(),3),'depth',round(float(np.median(a[live,3])),3),'beam m',np.percentile(beam,[5,50,95]).round(3),'mean RGB',a[live,:3].mean(0).round(5),'p95/max',np.percentile(a[live,0],[95,100]).round(4),flush=True)
 return a
try:
 a=trace(423)
 b=trace(423)
 assert np.array_equal(a,b) and np.mean(a[:,:,0])>1.e-5
 for i in range(4):trace(423+i)
 c=trace(423,24,1)
 d=trace(423,24,2)
 assert d[:,:,0].mean()>c[:,:,0].mean()
 two=trace(423,32,2)
 three=trace(423,32,3)
 assert three[:,:,0].mean()>two[:,:,0].mean()
 assert np.array_equal(three,trace(423,32,3))
 e=trace(423,8,1,2)
 assert not e[:,:,:3].any() and np.array_equal(e[:,:,3],a[:,:,3])
 for j in [525,526,861,862,960]:trace(j,24,2)
 print('PASS deterministic fixed pose, finite returns, second and third bounces, dark lamp and unchanged first intersection')
finally:
 push(bytes(4))
 proc.stdin.close(); print("exit",proc.wait(timeout=30))
