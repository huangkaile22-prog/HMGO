import {readFileSync} from 'node:fs'
import {stripTypeScriptTypes} from 'node:module'
import assert from 'node:assert/strict'
const load=name=>import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(readFileSync(new URL('../entry/src/main/ets/pages/'+name+'.ets',import.meta.url),'utf8'))).toString('base64'))
const {parseSGF,restore,snapshot,point,label,GridLayout}=await load('Game')
const {swatch}=await load('Options')
assert.equal(swatch(0,100,100),'#ff0000')
assert.equal(swatch(240,100,100),'#0000ff')
const g=parseSGF('(;SZ[11:7]VW[cc:jg];AB[cc:ee]AW[gg]PL[W];W[jg](;B[ef])(;B[ff]))')
assert.equal(g.setup.length,10)
assert.equal(g.nodes[0].turn,2)
assert.equal(g.nodes[0].board.length,77)
assert.equal(g.nodes[1].children.length,2)
assert.equal(point('K1',11,7),75)
assert.equal(label(75,11,0,7),'K1')
assert.deepEqual(restore(snapshot(g,0,128)).bounds(),[2,2,9,6])
for(const w of [300,420,740,1280]){
  const grid=new GridLayout(g,w)
  assert(grid.contains(9,6)&&!grid.contains(10,6))
  assert(grid.x+grid.d*2>0 && grid.y+grid.d*6<w)
}
assert.throws(()=>parseSGF('(;SZ[9:5];B[af])'))
assert.throws(()=>parseSGF('(;SZ[9]AB[bc:aa])'))
assert.throws(()=>parseSGF('(;SZ[9]VW[bb:kk])'))
assert.equal(parseSGF('(;SZ[7]AB[aa:cc];AE[bb])').setup.length,8)
console.log('PASS: presets color, rectangular SGF, VW, setup ranges, variations, archive and layout')
const {Square,scoreArea,framePhoto}=await load('Photo')
const box=new Square(10,20,300)
assert.deepEqual(box.drag(640,480,140,50,-1,-1),new Square(105,115,205))
assert.deepEqual(box.drag(640,480,500,500,0,0),new Square(340,180,300))
assert.deepEqual(box.drag(640,480,500,500,1,1),new Square(10,20,460))
const rgb=Uint8Array.from({length:48},(_,i)=>i)
assert.deepEqual([...new Uint8Array(new Square(1,1,2).crop(rgb.buffer,4))],[...rgb.slice(20,28),...rgb.slice(36,44)])
// A wide board can be taller on screen than the actual pixels. Only the
// visible source rows should reach the scanner, even after moving the frame.
const wide=Uint8Array.from({length:640*359*4},(_,i)=>i%251)
const full=framePhoto(new ArrayBuffer(wide.length),640,359)
assert.deepEqual(full,new Square(0,0,640))
assert.deepEqual(new Uint8Array(full.crop(wide.buffer,640,140)),wide)
const top=new Uint8Array(new Square(200,85,200).crop(wide.buffer,640,140))
assert.equal(top.length,200*145*4)
assert.deepEqual(top.slice(0,800),wide.slice(800,1600))
const bottom=new Uint8Array(new Square(0,440,200).crop(wide.buffer,640,140))
assert.equal(bottom.length,200*59*4)
assert.deepEqual(bottom.slice(-800),wide.slice(358*640*4,358*640*4+800))
assert.equal(new Square(0,0,128).crop(wide.buffer,640,140).byteLength,0)
const screenshot=new Uint8Array(420*900*4)
assert.deepEqual(framePhoto(screenshot.buffer,420,900),new Square(0,240,420))
for(let y=0;y<900;y++){
  for(let x=0;x<420;x++){
    // The heading bar above the board must not stretch the crop.
    if((y>447 && y<779 && x>52 && x<384) || (y>50 && y<65))
      screenshot.set([225,171,100,255],4*(y*420+x))
  }
}
const match=framePhoto(screenshot.buffer,420,900)
assert(match.x<53 && match.y<448 && match.x+match.side>=384 && match.y+match.side>=779)
assert(match.y>400 && match.side<390 && match.x+match.side<=420)
assert.deepEqual(scoreArea([0,1,0,2,0,0,1,0,2,0,0,1,0,2,0],5),[3,3,3])
assert.deepEqual(scoreArea(new Array(361).fill(0),19),[361,0,0])
console.log('PASS: square crop, clamping, RGBA rows, territory, shared boundaries')
assert.deepEqual(scoreArea([0,0,0,0,1,0,0,0,0],3),[8,0,0])
