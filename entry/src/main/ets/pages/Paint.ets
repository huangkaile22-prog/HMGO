import { Options, candidateRate, marker, lettering } from './Options'
import { Texture, stone } from './Skin'
import { Game, Report, Choice, point, columnName } from './Game'

const ink='#302640'


export function paint(ctx:CanvasRenderingContext2D,g:Game,r:Report|undefined,area:boolean,numbers:boolean,pv:string[],t:Texture,opts:Options):void {
  const w=ctx.width,n=g.n
  if(w<10) return
  const d=w/(n+1.6),o=d*1.3
  const X=(p:number):number=>o+(p%n)*d
  const Y=(p:number):number=>o+Math.floor(p/n)*d
  const disc=(x:number,y:number,radius:number):void=>{
    ctx.beginPath()
    ctx.arc(x,y,radius,0,Math.PI*2)
    ctx.fill()
  }
  ctx.drawImage(t.board,0,0,w,w)
  ctx.fillStyle='#37281D'
  ctx.textAlign='center'
  ctx.textBaseline='middle'
  ctx.font=Math.min(14,d*0.56)+'vp sans-serif'
  for(let i=0;i<n;i++){
    const t=o+i*d
    ctx.lineWidth=i===0||i===n-1?1.2:0.65
    ctx.strokeStyle='#382418'
    ctx.beginPath()
    ctx.moveTo(o,t)
    ctx.lineTo(w-o,t)
    ctx.moveTo(t,o)
    ctx.lineTo(t,w-o)
    ctx.stroke()
    if(!opts.coordinates) continue
    const name=columnName(i,opts.coordinateStyle)
    for(const u of [o*0.36,w-o*0.36]){
      ctx.fillText(name,t,u,d*0.94)
      ctx.fillText(String(n-i),u,t)
    }
  }
  ctx.fillStyle='#442C18'
  const s=n===9?2:3
  for(const x of [s,(n-1)/2,n-1-s]){
    for(const y of [s,(n-1)/2,n-1-s]){
      if(n!==19 && (x===(n-1)/2)!==(y===(n-1)/2)) continue
      disc(o+x*d,o+y*d,d*0.116)
    }
  }
  let b=g.cur().board
  const tags=new Array<number>(n*n).fill(0)
  if(pv.length){
    const temp=new Game(n)
    temp.cur().board=b.slice()
    temp.cur().turn=g.cur().turn
    for(let i=0;i<pv.length;i++){
      const p=point(pv[i],n)
      if(!temp.play(p)) break
      if(p>=0) tags[p]=i+1
    }
    b=temp.cur().board
  } else if(numbers){
    g.moves(g.at).forEach((m,i)=>{ if(m.p>=0) tags[m.p]=i+1 })
  }
  for(let p=0;p<n*n;p++){
    const x=X(p),y=Y(p)
    if(b[p]){
      const black=b[p]===1
      stone(ctx,t,x,y,d,black)
      if(tags[p]>0){
        ctx.strokeStyle=black?'#171717':'#F9F6EE'
        ctx.lineWidth=d*0.055
        ctx.fillStyle=black?'#FFFFFF':'#101916'
        ctx.font='bold '+d*(tags[p]>99?0.39:0.52)+'vp sans-serif'
        ctx.strokeText(String(tags[p]),x,y)
        ctx.fillText(String(tags[p]),x,y)
      } else if(opts.lastMove && p===g.cur().p && !pv.length){
        ctx.fillStyle='#FF7042'
        disc(x,y,d*0.145)
      }
    }
    if(area && r && !pv.length){
      const value=r.ownership[p],z=d*0.5*Math.abs(value)
      ctx.fillStyle=value>0?'#101719DF':'#FFFFFFDF'
      ctx.fillRect(x-z/2,y-z/2,z,z)
    }
  }
  if(r && !pv.length) r.moveInfos.slice(0,opts.count).forEach((m:Choice,i:number)=>{
    const p=point(m.move,n)
    if(p<0) return
    const x=X(p),y=Y(p)
    const count=Math.min(opts.count,r.moveInfos.length)
    ctx.fillStyle=marker(i,count)
    disc(x,y,d*0.477)
    ctx.lineWidth=d*0.038
    ctx.strokeStyle='#FFF8EA'
    ctx.stroke()
    const rate=candidateRate(m.winrate,g.cur().turn,opts.perspective)
    const text=Math.round(rate*100)+'%'
    ctx.fillStyle=lettering(i,count)
    ctx.font='bold '+Math.min(19,d*0.48)+'vp sans-serif'
    const width=ctx.measureText(text).width
    ctx.save()
    ctx.translate(x,y)
    ctx.scale(Math.min(1,d*0.84/Math.max(1,width)),1)
    ctx.strokeStyle='#10152B'
    ctx.lineWidth=d*0.063
    ctx.strokeText(text,0,0)
    ctx.fillText(text,0,0)
    ctx.restore()
  })
  const next=g.recorded()
  if(opts.showActual && next && next.p>=0 && !pv.length){
    const x=X(next.p),y=Y(next.p)
    const match=r?.moveInfos.slice(0,opts.count).some((m:Choice)=>point(m.move,n)===next.p)
    if(!match){
      ctx.save()
      ctx.globalAlpha=0.76
      stone(ctx,t,x,y,d,next.c===1)
      ctx.restore()
    }
    ctx.beginPath()
    ctx.arc(x,y,d*0.5,0,Math.PI*2)
    ctx.strokeStyle='#FFF8EA'
    ctx.lineWidth=d*0.14
    ctx.stroke()
    ctx.strokeStyle='#CE4B14'
    ctx.lineWidth=d*0.086
    ctx.stroke()
  }
}
export function chart(ctx:CanvasRenderingContext2D,g:Game,threshold:number):void {
  const w=ctx.width,h=ctx.height,ids=g.line()
  ctx.clearRect(0,0,w,h)
  const x=(i:number):number=>3+(w-6)*i/Math.max(1,ids.length-1)
  const y=(v:number):number=>4+(h-8)*(1-v)
  ctx.fillStyle='#D9E3DC'
  ctx.fillRect(0,h/2,w,1)
  for(let i=0;i<ids.length;i++){
    const cur=g.nodes[ids[i]],s=cur.stats
    if(!s) continue
    const prev=g.nodes[cur.parent]?.stats
    ctx.fillStyle=ink
    ctx.beginPath()
    ctx.arc(x(i),y(s.winrate),1.8,0,Math.PI*2)
    ctx.fill()
    if(prev){
      const loss=(prev.winrate-s.winrate)*(cur.c===1?1:-1)
      ctx.strokeStyle=loss>=threshold/100?'#D55432':'#6955AC'
      ctx.lineWidth=2
      ctx.beginPath()
      ctx.moveTo(x(i-1),y(prev.winrate))
      ctx.lineTo(x(i),y(s.winrate))
      ctx.stroke()
    }
  }
  ctx.fillStyle='#C28A3D'
  ctx.fillRect(x(g.cur().depth)-1,0,2,h)
}



