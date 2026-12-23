"""Train HMGO's local intersection classifier with NumPy. No downloaded weights."""
import numpy as np
from pathlib import Path
rng=np.random.default_rng(20498)
def sample(n):
    def rand(lo,hi):
        return rng.uniform(lo,hi,(n,1,1))
    y,x=np.mgrid[-5:6,-5:6]/10
    x=x*rand(.86,1.15)+rand(-.12,.12)
    y=y*rand(.86,1.15)+rand(-.12,.12)
    exposure=rand(.46,1.16)
    base=rand(115,222)
    warm=rand(15,125)
    base=base+rand(-22,22)*x+rand(-22,22)*y
    lum=base.copy()
    sat=warm+np.zeros_like(lum)
    line=(np.minimum(abs(x),abs(y))<rand(.012,.05)) | ((x*x+y*y<.01)&(rand(0,1)<.22))
    lum=np.where(line,lum*rand(.08,.66),lum)
    sat=np.where(line,sat*.3,sat)
    labels=rng.integers(3,size=(n,1,1))
    radius=rand(.37,.505)
    for dx,dy in [(1,0),(-1,0),(0,-1),(0,1),(0,0)]:
        color=labels if dx==dy==0 else rng.integers(3,size=(n,1,1))
        u=x-dx-rand(-.065,.065)
        v=y-dy-rand(-.065,.065)
        d=np.sqrt(u*u+v*v)
        active=color!=0
        shadow=active & (d<radius+.06)
        lum=np.where(shadow,lum*.6,lum)
        mask=active & (d<radius)
        black=color==1
        light=np.where(black,rand(8,55),rand(193,260))
        light=light+rand(-35,35)*u+rand(-35,35)*v
        light+=rand(0,160)*np.exp(-((u-rand(-.28,.28))**2+(v-rand(-.28,.28))**2)/rand(.006,.032))
        edge=(d>radius-rand(0,.05)) & (rand(0,1)<.65)
        lum=np.where(mask,np.where(edge,light*.3,light),lum)
        sat=np.where(mask,rand(-5,22),sat)
    noise=rand(0,9)
    lum=np.clip(lum*exposure+rng.normal(size=x.shape)*noise,0,255)
    sat=sat*exposure+rng.normal(size=x.shape)*noise
    ref=np.clip(base[:,5,5,None,None]*exposure+rand(-12,12),40,250)
    warmth=warm*exposure+rand(-10,10)
    a=np.stack([lum/128-1,(lum-ref)/100,sat/100,(sat-warmth)/80],axis=-1)
    return a.reshape(n,-1).astype('f'),labels.ravel()

w=[(rng.normal(size=(484,40))*.06).astype('f'),np.zeros(40,'f'),
   (rng.normal(size=(40,3))*.15).astype('f'),np.zeros(3,'f')]
m=[np.zeros_like(p) for p in w]
v=[np.zeros_like(p) for p in w]
def predict(x):
    hidden=np.maximum(0,x@w[0]+w[1])
    return hidden,hidden@w[2]+w[3]
for step in range(1,451):
    x,y=sample(384)
    h,p=predict(x)
    p=np.exp(p-p.max(1,keepdims=True))
    p/=p.sum(1,keepdims=True)
    p[np.arange(len(y)),y]-=1
    p/=len(y)
    d=(p@w[2].T)*(h>0)
    for k,g in enumerate([x.T@d,d.sum(0),h.T@p,p.sum(0)]):
        m[k]=.9*m[k]+.1*g
        v[k]=.999*v[k]+.001*g*g
        w[k]-=.002*np.sqrt(1-.999**step)/(1-.9**step)*m[k]/(np.sqrt(v[k])+1e-7)
x,y=sample(4096)
print('Synthetic patch accuracy:',(predict(x)[1].argmax(1)==y).mean())
np.concatenate([p.ravel() for p in w]).astype('<f4').tofile(Path('entry/src/main/resources/rawfile/hmstone.bin'))
