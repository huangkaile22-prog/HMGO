import {readFileSync} from 'node:fs'
import {stripTypeScriptTypes} from 'node:module'
import assert from 'node:assert/strict'
const src=readFileSync(new URL('../entry/src/main/ets/pages/Game.ets',import.meta.url),'utf8')
const {Game,parseSGF,point,label,snapshot,restore}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(src)).toString('base64'))
for(const n of [9,13,19]){
  for(let i=0;i<n*n;i++) assert.equal(point(label(i,n),n),i)
}
const g=new Game(9)
assert(g.play(1))
assert(g.play(0))
assert(!g.play(0))
assert(g.play(9))
assert.equal(g.cur().caps[1],1)
assert(!g.play(0))
const ko=parseSGF('(;SZ[9]AB[ab][ba][cb]AW[bb][ac][cc][bd]PL[B])')
assert(ko.play(19))
assert.equal(ko.cur().board[10],0)
assert(!ko.play(10))
assert(ko.play(-1))
assert(ko.play(-1))
assert(ko.play(10))
const a=parseSGF(String.raw`(;SZ[13]KM[6.5]PB[黑]PW[白]C[目录\] ;()]AB[dd][jj]HA[2];W[dj](;B[jd]C[abc];W[])(;B[hh];W[ff]))`)
assert.equal(a.cur().turn,2)
assert.equal(a.cur().comment,'目录] ;()')
assert.equal(a.line().length,4)
assert.equal(a.nodes[1].children.length,2)
assert.equal(a.nodes[3].p,-1)
assert.equal(a.sgf(),parseSGF(a.sgf()).sgf())
a.at=1
assert(a.play(0))
assert.equal(a.nodes[1].children.length,3)
assert.equal(parseSGF(a.sgf()).nodes.length,7)
a.at=2
a.play(4)
a.cur().stats={visits:16,winrate:0.62,scoreLead:1}
const b=restore(JSON.parse(JSON.stringify(snapshot(a,1,128))))
assert.deepEqual(b.moves(b.at),a.moves(a.at))
assert.deepEqual(b.cur().stats,a.cur().stats)
assert.equal(b.sgf(),a.sgf())
assert.throws(()=>parseSGF('(;SZ[19];B[aa];W[aa])'))
assert.throws(()=>parseSGF('(;SZ[21])'))
assert.throws(()=>parseSGF('(;SZ[9];B[zz])'))
console.log('PASS: coordinates, capture, suicide, ko, passes, setup, branching, SGF roundtrip and invalid input')
assert.equal(parseSGF('(;RU[Chinese]KM[375]AP[foxwq])').komi,7.5)
for (const file of process.argv.slice(2)) {
  const game=parseSGF(readFileSync(file,'utf8'))
  const restored=parseSGF(game.sgf())
  assert.deepEqual(restored.nodes,game.nodes)
  const id=game.line().at(-1)
  console.log('SGF roundtrip PASS',game.komi, game.nodes[id].depth)
  if(process.env.HMGO_QUERIES){
    const {appendFileSync}=await import('node:fs')
    for(const step of [0,Math.floor(id/2),id]){
      const query={path:'quick.bin.gz',size:game.n,turn:game.nodes[step].turn,komi:game.komi,moves:game.moves(step),setup:game.setup,limit:8}
      appendFileSync(process.env.HMGO_QUERIES,JSON.stringify(query)+'\n')
    }
  }
}

