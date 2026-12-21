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
