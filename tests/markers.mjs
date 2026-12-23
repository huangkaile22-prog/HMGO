import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import assert from 'node:assert/strict'
const read=name=>readFileSync(new URL('../entry/src/main/ets/pages/'+name+'.ets',import.meta.url),'utf8')
const moduleURL=src=>'data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(src)).toString('base64')
const opts=moduleURL(read('Options'))
const {Options,candidateRate,marker,lettering}=await import(opts)
const game=moduleURL(read('Game'))
const { Game,parseSGF,restore,snapshot,label }=await import(game)
const paintSource=read('Paint').replace('Report, Choice,','').replace("from './Options'","from '"+opts+"'").replace("from './Game'","from '"+game+"'").replace(/import .* from '.\/Skin'/,'function stone(){}')
const { paint }=await import(moduleURL(paintSource))
for(let n=1;n<=8;n++){
  let prev=256
  for(let i=0;i<n;i++){
    const bg=marker(i,n),alpha=parseInt(bg.slice(1,3),16)
    assert.equal(bg.slice(3),'182453')
    assert(alpha<prev && alpha>=110)
    assert.equal(lettering(i,n),'#FFFFFF')
    prev=alpha
  }
}
assert.equal(candidateRate(.37,2,0),.37)
assert.equal(candidateRate(.37,2,1),.63)
assert.equal(candidateRate(.37,1,1),.37)
const options=new Options()
options.coordinates=false
const report={moveInfos:['A1','B1','C1','D1','E1','F1','G1','H1'].map((move,order)=>({move,order,winrate:(90-order*10)/100}))}
for(const n of [9,13,19]) for(const count of [1,3,5,8]){
  const labels=[]
  const ctx=new Proxy({width:343,fillText(t){labels.push(t)},measureText(t){return {width:t.length*6}}},{get:(obj,key)=>obj[key]??(()=>{})})
  options.count=count
  paint(ctx,new Game(n),report,false,false,[],{},options)
  assert.deepEqual(labels,['90%','80%','70%','60%','50%','40%','30%','20%'].slice(0,count))
}
assert.equal(read('Index').match(/this\.skinStrip\(\)/g).length,1)
const sgf=parseSGF('(;SZ[9];B[ai](;W[];B[cc])(;W[bd]))')
assert.equal(label(sgf.recorded().p,9),'A1')
const marks=[],texts=[]
const canvas=new Proxy({width:343,stroke(){marks.push(this.strokeStyle)},fillText(s){texts.push(s)},measureText(s){return {width:s.length*6}}},{get:(o,k)=>o[k]??(()=>{})})
function drawsRing(pv=[],analysis=report){
  marks.length=texts.length=0
  paint(canvas,sgf,analysis,false,false,pv,{},options)
  return marks.includes('#CE4B14')
}
assert(drawsRing())
assert.equal(texts.filter(s=>s==='90%').length,1)
assert(!drawsRing(['B1']))
options.showActual=false
assert(!drawsRing())
options.showActual=true
assert(drawsRing([],null))
sgf.at=sgf.cur().children[0]
sgf.cur().chosen=1
assert.equal(label(sgf.recorded().p,9),'停着')
assert(!drawsRing())
assert.equal(restore(snapshot(sgf,0,32)).recorded().p,-1)
sgf.at=sgf.cur().children[0]
assert.equal(label(sgf.recorded().p,9),'C7')
sgf.at=sgf.cur().children[0]
assert.equal(sgf.recorded(),undefined)
assert(!drawsRing())
console.log('PASS: recorded move, overlap, preview, visibility, branches, pass, restore and end')
console.log('PASS: rank opacity, uniform hue, perspective, candidate labels and count on 9/13/19 boards')

for(const [style,last] of [[0,'T'],[1,'19'],[2,'十九']]){
  options.coordinateStyle=style
  options.coordinates=true
  texts.length=0
  paint(canvas,new Game(19),undefined,false,false,[],{},options)
  assert.equal(texts.length,76)
  assert.equal(texts[36],last)
  assert.equal(texts[74],'1')
  assert.equal(label(360,19,style),last+(style===0?'':'·')+'1')
  assert.equal(label(-1,19,style),'停着')
  options.coordinates=false
  texts.length=0
  paint(canvas,new Game(19),undefined,false,false,[],{},options)
  assert.deepEqual(texts,[])
}
console.log('PASS: three coordinate systems, hidden labels and pass')
const squares=[]
const areaCtx=new Proxy({width:324,fillRect(x,y,w,h){if(w<100)squares.push(this.fillStyle)}},{get:(o,k)=>o[k]??(()=>{})})
const pos=new Game(9)
pos.cur().board.splice(0,4,1,2,1,2)
const ownership=[1,-1,-0.9,0.95,0.8,-0.9,0.1,-0.2]
paint(areaCtx,pos,{moveInfos:[],ownership},true,false,[],{},options)
assert.deepEqual(squares.filter(s=>s==='#000000'||s==='#FFFFFF'),['#FFFFFF','#000000','#000000','#FFFFFF'])
console.log('PASS: territory and dead stones only')
