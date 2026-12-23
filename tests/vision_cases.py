"""Extra offline checks for display photos and (optionally) the Imago test zip.

python tests/vision_cases.py ./check [path/to/imago-tests.zip]
No album data, network access or third-party code is required.
"""
import io
import struct
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

import numpy as np


def run(exe, cases):
    # Batch invocations to keep Windows process launch overhead small.
    with tempfile.TemporaryDirectory() as tmp:
        batch = []
        def flush():
            raw = subprocess.check_output([exe, *(path for path, _ in batch)], text=True)
            rows = raw.splitlines()
            assert len(rows) == len(batch)
            for (_, case), row in zip(batch, rows):
                fields = row.split()
                size = int(fields[0])
                yield case, size, fields[1] if size else ''
            batch.clear()

        for ident, pixels in cases:
            h, w, _ = pixels.shape
            rgba = np.full((h, w, 4), 255, dtype=np.uint8)
            rgba[:, :, :3] = pixels
            path = Path(tmp) / f'{len(batch)}.rgba'
            path.write_bytes(struct.pack('<ii', w, h) + rgba.tobytes())
            batch.append((path, ident))
            if len(batch) == 8:
                yield from flush()
        if batch:
            yield from flush()


def screen(n, seed, style, angle, warp, density, size, margin):
    # Projective render with black and white bevels, board lines, and display aliasing.
    rng=np.random.default_rng(seed)
    py,px=np.indices((size,size),dtype=np.float32)
    u=(px-size*.5)/size;v=(py-size*.5)/size
    c,s=np.cos(angle),np.sin(angle)
    x,y=c*u+s*v,c*v-s*u
    x=(x/(1+y*warp)/margin+.5)*(n-1)
    y=(y/(1+y*warp)/margin+.5)*(n-1)
    i,j=x.round().astype(int),y.round().astype(int)
    rx,ry=x-i,y-j
    on=(i>=0)&(j>=0)&(i<n)&(j<n)
    board=np.array([[222,182,105],[235,214,151],[210,180,130],[192,190,183],[220,192,140],[220,192,140]][style],np.float32)
    arr=board+np.broadcast_to(rng.normal(size=(1,size,1)).astype('f')*4,(size,size,1))
    on_line=(np.minimum(abs(rx),abs(ry))<.0016*(n-1))&(x>-.035)&(y>-.035)&(x<n-.965)&(y<n-.965)
    star=((i==n//2)&(j==n//2)&(rx*rx+ry*ry<.012))
    arr[on_line|star]*=.17
    truth=rng.choice(3,(n,n),p=[1-density,density*.5,density*.5])
    cell=truth[j%n,i%n]
    if style==2:
        rx-=rng.uniform(-.12,.12,(n,n))[j%n,i%n]
        ry-=rng.uniform(-.12,.12,(n,n))[j%n,i%n]
    r=rx*rx+ry*ry
    occ=on&(cell!=0)&(r<.46**2)
    arr[(cell!=0)&((rx-.033)**2+(ry-.05)**2<.48**2)]*=.48
    value=np.where(cell==1,26.,224.)-24*ry-70*r+106*np.exp(-((rx+.19)**2+(ry+.19)**2)*43)
    arr[occ]=value[occ,None]
    if style in [0,1,4,5]:
        # Number-like strokes across the center, and a triangular last-move marker
        marked=occ&((i+2*j)%5==1)&(abs(ry)<.15)&((abs(rx-.07)<.042)|(abs(rx+.085)<.031))
        arr[marked]=np.where((cell==1)[marked,None],230.,25.)
        a=occ&((i+7*j)%29==0)&(rx>.02)&(ry>.01)&(rx+ry<.39)
        arr[a]=np.where((cell==1)[a,None],236.,17.)
    arr[~on]=[38,40,47]
    arr*=1+(.34*u+.14*v)[:,:,None]
    if style in [0,1,4,5]:
        strength=[28,38,0,0,44,20][style]
        ripple=strength*(np.sin(px*2.54+py*.026)+.55*np.sin(py*2.85+px*.054))
        arr+=ripple[:,:,None]
        arr[:,:,0]+=strength*.52*np.sin(px*2.9+py*.09)
        arr[:,:,2]+=strength*.52*np.sin(px*2.9+py*.09+3.14)
    if style==4:arr*=.57
    if style==5:arr*=1.22
    arr+=rng.normal(0,4,arr.shape).astype('f')
    return np.clip(arr,0,255).astype('uint8'),''.join(str(k) for k in truth.ravel())


def cases():
    # Render distinct positions at each resolution so resize and aliasing
    # mistakes can't be hidden by repeatedly testing the same grid.
    views = [(0, .04, .10, 640, .84), (.045, -.06, .62, 725, .87),
             (-.145, .17, .80, 660, .74), (.18, -.17, .82, 525, .72),
             (-.04, 0, .80, 426, .88), (.055, .04, .87, 575, .89)]
    for n in (9, 13, 19):
        for style in range(6):
            for j, options in enumerate(views):
                seed = 701 + n*6 + style*36 + j
                image, truth = screen(n, seed, style, *options)
                yield (f'{n}x{n}/{style}/{j}', n, truth), image

    y, x = np.indices((700, 700))
    wood = np.full((700, 700, 3), [194, 160, 104], np.float32)
    yield ('flat', 0, ''), wood
    yield ('stripes', 0, ''), wood * ((x % 36 > 1) + .05)[:, :, None]
    yield ('tiles', 0, ''), wood * ((((x//31+y//31) % 2) > 0)*.9 + .06)[:, :, None]
    yield ('noise', 0, ''), np.random.default_rng(42).uniform(0, 255, wood.shape)


def photos(path):
    from PIL import Image
    with zipfile.ZipFile(path) as z:
        for name in sorted(z.namelist()):
            if not name.endswith('.jpg'):
                continue
            # Include the original project's "skip" cases, even occluded ones.
            truth = ''.join(z.read(name[:-4]+'.txt').decode().split())
            assert len(truth) == 361 and set(truth) <= set('.BW')
            image = Image.open(io.BytesIO(z.read(name))).convert('RGB')
            image.thumbnail((1600, 1600))
            yield (Path(name).stem, truth.translate(str.maketrans('.BW', '012'))), np.asarray(image)


def evaluate(exe, path):
    boards = exact = errors = 0
    for (name, truth), size, result in run(exe, photos(path)):
        diff = sum(a != b for a, b in zip(truth, result)) if size == 19 else 361
        if diff:
            print(f'{name}: size={size}, {diff} mismatches')
        boards += 1
        exact += int(diff == 0)
        errors += diff
    print(f'Imago: {exact}/{boards} exact boards, {361*boards-errors}/{361*boards} intersections')
    assert boards == 52 and errors <= 0.01*boards*361


if __name__ == '__main__':
    executable = Path(sys.argv[1]).resolve()
    for (name, size, truth), n, result in run(executable, cases()):
        assert (n, result) == (size, truth), f'{name}: got {n}, incorrect board'
    print('PASS: 108 simulated photos and 4 non-board cases')
    if len(sys.argv) > 2:
        evaluate(executable, sys.argv[2])
