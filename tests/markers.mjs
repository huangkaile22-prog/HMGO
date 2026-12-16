import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import assert from 'node:assert/strict'
const read=name=>readFileSync(new URL('../entry/src/main/ets/pages/'+name+'.ets',import.meta.url),'utf8')
const moduleURL=src=>'data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(src)).toString('base64')
const opts=moduleURL(read('Options'))
const {Options,candidateRate,marker,lettering}=await import(opts)
const game=moduleURL(read('Game'))
const { Game }=await import(game)
const paintSource=read('Paint').replace('Report, Choice,','').replace("from './Options'","from '"+opts+"'").replace("from './Game'","from '"+game+"'").replace(/import .* from '.\/Skin'/,'function stone(){}')
const { paint }=await import(moduleURL(paintSource))
const luminance=hex=>hex.slice(1).match(/../g).map(v=>parseInt(v,16)/255).map(v=>v<=.04045?v/12.92:((v+.055)/1.055)**2.4).reduce((l,v,i)=>l+v*[.2126,.7152,.0722][i],0)
for(let n=1;n<=8;n++){
  let prev=-1
  for(let i=0;i<n;i++){
    const bg=luminance(marker(i,n)),fg=luminance(lettering(i,n))
    assert(bg>prev)
    assert((Math.max(fg,bg)+.05)/(Math.min(fg,bg)+.05)>=4.5,'contrast '+i+' '+n)
    prev=bg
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
console.log('PASS: rank brightness, contrast, perspective, candidate labels and count on 9/13/19 boards')

