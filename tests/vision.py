"""Run native scanner on reproducible pixel arrays and optional public photo. Needs NumPy, Pillow."""
import hashlib
import struct
import subprocess
import sys
import tempfile
from pathlib import Path
import numpy as np

def scan(rgb):
    h,w,_=rgb.shape
    with tempfile.TemporaryDirectory() as folder:
        file=Path(folder)/'input.rgba'
        rgba=np.full((h,w,4),255,np.uint8)
        rgba[:,:,:3]=rgb
        file.write_bytes(struct.pack('<ii',w,h)+rgba.tobytes())
        out=subprocess.check_output([sys.argv[1],str(file)],text=True).split(' ')
        return int(out[0]),out[1]

def fixture(n,angle,warp,seed,density=.45):
    rng=np.random.default_rng(seed)
    size=640
    y,x=np.indices((size,size),dtype=np.float32)/size-0.5
    u=x*np.cos(angle)+y*np.sin(angle)
    v=y*np.cos(angle)-x*np.sin(angle)
    x=(u/(1+v*warp)/0.73+0.5)*(n-1)
    y=(v/(1+v*warp)/0.73+0.5)*(n-1)
    i=x.round().astype(int)
    j=y.round().astype(int)
    rx,ry=x-i,y-j
    grid=(i>=0)&(i<n)&(j>=0)&(j<n)
    rgb=np.zeros((size,size,3),np.float32)+[50,56,62]
    rgb[grid]=[192,148,90]
    rgb[grid & (np.minimum(abs(rx),abs(ry))<0.002*(n-1)) & (x>=-0.05)&(y>=-0.05)&(x<=n-0.95)&(y<=n-0.95)]=[35,20,16]
    truth=rng.choice([0,1,2],size=(n,n),p=[1-density,density/2,density/2])
    cells=truth[j%n,i%n]
    radius=(rx*rx+ry*ry)**0.5
    for color,base in [(1,30),(2,220)]:
        mask=grid&(cells==color)&(radius<0.465)
        rgb[mask]=(base-15*ry[mask]+20*np.exp(-((rx[mask]+0.2)**2+(ry[mask]+0.2)**2)*22))[:,None]
    rgb=rgb*(0.95+0.18*u[:,:,None])+rng.normal(0,4,rgb.shape)
    return rgb.clip(0,255).astype('uint8'),''.join(map(str,truth.ravel()))

total=errors=perfect=0
for size in (9,13,19):
    for k,(angle,warp) in enumerate([(0,0),(0.1,0),(-0.15,0.12),(0.06,-0.2),(0.22,0.25),(-0.09,0.3)]):
        arr,truth=fixture(size,angle,warp,101+size+k)
        n,pred=scan(arr)
        diff=sum(a!=b for a,b in zip(pred,truth)) if size==n else len(truth)
        total+=len(truth)
        errors+=diff
        perfect+=int(diff==0)
        if diff: print('Mismatch:',size,k,n,diff)
print('Synthetic:',total-errors,'/',total,'points;',perfect,'/ 18 exact boards')
if len(sys.argv)>2:
    from PIL import Image
    path=Path(sys.argv[2])
    assert hashlib.sha256(path.read_bytes()).hexdigest()=='948d059d814c92077ea2a2c0b19199618d3abcc7f4f0d44059b3c830f53c8619'
    n,pred=scan(np.asarray(Image.open(path).convert('RGB')))
    truth="""..........B........
...BBWW.WB.BW......
.BBWWBW.WWBBBBBBWW.
.BWWBB..BW.WWBWBW.W
.....B..BW.W.WWBBW.
.W.W....BW.WWWBWWWW
.....B..B.WB..BWBW.
...BW.B...WBW.BWB..
...WW..B..BWB.BBB..
..W...WB.BB.B......
..BB.B.W.WB.WWW.W..
.....BWW.WWBBBWW...
..W.WBBBBWWWWWWBB..
.........WBBWBBW...
.B.BW.....WBBBWBB..
....BB.W.W...BWWB..
...W.......BBWW.WW.
....B.B..B....W....
...................""".replace('\n','').translate(str.maketrans('.BW','012'))
    assert n==19 and pred==truth
    print('Public fixture: 361/361 points; 80 black, 82 white')
    from PIL import ImageEnhance,ImageFilter
    photo=Image.open(path).convert('RGB')
    for crop in [(220,30,1040,850),(275,80,987,792),(0,0,1280,854)]:
        orig=photo.crop(crop)
        for angle,brightness,blur in [(0,1,0),(0,.52,0),(0,1.32,0),(0,1,1.5),(4,.87,.7),(-5,1.13,0)]:
            frame=ImageEnhance.Brightness(orig).enhance(brightness)
            frame=frame.rotate(angle,resample=Image.Resampling.BILINEAR,expand=True)
            assert scan(np.asarray(frame.filter(ImageFilter.GaussianBlur(blur))))==(19,truth)
    print('PASS: 18 transformations of the public photo')
assert errors==0
for n in (9,13,19):
    for k,(a,b) in enumerate([(0,0),(.1,.12),(-.17,-.15)]):
        frame,labels=fixture(n,a,b,n+k+888,.83)
        assert scan(frame)==(n,labels)
    for i in range(18):
        frame,labels=fixture(n,(i%6-3)*.074,(i%5-2)*.118,691+i,[.28,.56,.8][i//6])
        assert scan(frame)==(n,labels)
print('PASS: 9 dense and 54 additional synthetic boards')
