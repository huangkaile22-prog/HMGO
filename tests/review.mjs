import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {stripTypeScriptTypes} from 'node:module'
const source=readFileSync(new URL('../entry/src/main/ets/pages/Game.ets',import.meta.url),'utf8')
const {Game,Review,rate,evaluation,restore,snapshot}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(source)).toString('base64'))
const before={visits:32,winrate:0.50,scoreLead:0,best:0,gap:6}
const after=(winrate,scoreLead=0)=>({visits:16,winrate,scoreLead})
for(const side of [1,2]){
  const sign=side===1?1:-1
  const grade=(loss,points=0,p=1)=>rate(before,after(.5-loss*sign/100,-points*sign),side,p,1,19).grade
  assert.equal(grade(0,0,0),0)
  assert.equal(grade(1.5,.75),1)
  assert.equal(grade(2),2)
  assert.equal(grade(5),3)
  assert.equal(grade(12),4)
  assert.equal(grade(0,2),3)
  assert.equal(grade(0,5),4)
  assert.equal(grade(14,0,0),4)
}
const info=evaluation({rootInfo:after(.5),moveInfos:[{move:'D4',visits:12,winrate:.40},{move:'F4',visits:3,winrate:.47}]},19,2)
assert(Math.abs(info.gap-7)<.001)
const g=new Game()
g.cur().stats=before
for(const [p,w] of [[0,.5],[1,.51],[2,.49],[3,.54],[4,.42],[-1,.42]]){assert(g.play(p));g.cur().stats=after(w)}
assert(g.play(5))
const result=new Review(restore(JSON.parse(JSON.stringify(snapshot(g,0,128)))))
assert.deepEqual(result.counts[0],[1,1,1,1,1])
assert.deepEqual(result.totals,[5,3,2])
assert.equal(result.pending,1)
assert.equal(result.share(0,0),20)
assert.equal(result.share(2,3),50)
assert.equal(result.select(1,4)[0].depth,5)
assert.equal(result.select(2,1)[0].depth,2)
g.at=1
assert(g.play(22))
g.cur().stats=after(.5)
assert.equal(new Review(g).moves.length,2)
console.log('PASS: five grades, both perspectives, thresholds, ratios, session, pass, pending, branches and jump targets')
