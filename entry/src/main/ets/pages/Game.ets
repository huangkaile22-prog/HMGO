export interface Move { p:number; c:number }
export interface Info { winrate:number; scoreLead:number; visits:number; best?:number; gap?:number }
export interface Choice extends Info { order:number; move:string; pv:string[] }
export interface Report {
  rootInfo:Info
  moveInfos:Choice[]
  ownership:number[]
  done:boolean
  error?:string
}
export interface Query {
  path:string
  size:number
  komi:number
  turn:number
  moves:Move[]
  setup:Move[]
  limit:number
}
export const cols='ABCDEFGHJKLMNOPQRST'
const sg='abcdefghijklmnopqrs'
export function point(s:string,n:number):number {
  return s.toLowerCase()==='pass' ? -1 : (n-Number(s.substring(1)))*n+cols.indexOf(s[0])
}
const chineseColumns:string[]=['一','二','三','四','五','六','七','八','九','十','十一','十二','十三','十四','十五','十六','十七','十八','十九']
export function columnName(i:number,style:number):string {
  if(style===1) return String(i+1)
  if(style===2) return chineseColumns[i]
  return cols.charAt(i)
}
export function label(p:number,n:number,style:number=0):string {
  if(p<0) return '停着'
  return columnName(p%n,style)+(style===0?'':'·')+(n-Math.floor(p/n))
}
export class Position {
  children:number[]=[]
  chosen=0
  comment=''
  stats:Info | undefined=undefined
  turn=1
  caps:number[]=[0,0,0]
  board:number[]
  parent:number
  p:number
  c:number
  depth:number
  constructor(board:number[],parent:number=-1,p:number=-1,c:number=0,depth:number=0) {
    this.board=board
    this.parent=parent
    this.p=p
    this.c=c
    this.depth=depth
  }
}
function group(board:number[],n:number,p:number):number[] {
  const stones=[p]
  for(let i=0;i<stones.length;i++){
    const v=stones[i]
    const adj=[v-n,v+n,v%n===0?-1:v-1,v%n===n-1?-1:v+1]
    for(const a of adj){
      if(board[a]===0) return []
      if(board[a]===board[p] && stones.indexOf(a)<0) stones.push(a)
    }
  }
  return stones
}
export class Game {
  nodes:Position[]=[]
  at=0
  setup:Move[]=[]
  black='黑棋'
  white='白棋'
  result=''
  n:number
  komi:number
  constructor(n:number=19,komi:number=7.5){
    this.n=n
    this.komi=komi
    this.nodes.push(new Position(new Array<number>(n*n).fill(0)))
  }
  recorded():Position|undefined {
    return this.nodes[this.cur().children[0]]
  }
  cur():Position { return this.nodes[this.at] }
  line():number[] {
    const ids=[0]
    let node=this.nodes[0]
    while(node.children.length>0){
      const id=node.children[node.chosen]
      ids.push(id)
      node=this.nodes[id]
    }
    return ids
  }
  moves(id:number):Move[]{
    const ms:Move[]=[]
    while(id>0){
      const x=this.nodes[id]
      ms.push({p:x.p,c:x.c})
      id=x.parent
    }
    return ms.reverse()
  }
  play(p:number,c:number=this.cur().turn):boolean {
    const a=this.cur()
    for(let i=0;i<a.children.length;i++){
      const b=this.nodes[a.children[i]]
      if(b.p===p && b.c===c){ a.chosen=i; this.at=a.children[i]; return true }
    }
    const b=a.board.slice()
    let taken=0
    if(p!==-1){
      if(b[p]!==0) return false
      b[p]=c
      const n=this.n
      for(const q of [p-n,p+n,p%n===0?-1:p-1,p%n===n-1?-1:p+1]){
        if(b[q]!==3-c) continue
        for(const dead of group(b,n,q)){ b[dead]=0; taken++ }
      }
      if(group(b,n,p).length>0) return false
      if(a.parent>=0 && b.join('')===this.nodes[a.parent].board.join('')) return false
    }
    const node=new Position(b,this.at,p,c,a.depth+1)
    node.turn=3-c
    node.caps=a.caps.slice()
    node.caps[c]+=taken
    this.at=this.nodes.length
    a.chosen=a.children.length
    a.children.push(this.at)
    this.nodes.push(node)
    return true
  }
  sgf():string {
    const xy=(p:number):string=>p<0?'':sg.charAt(p%this.n)+sg.charAt(Math.floor(p/this.n))
    const esc=(s:string):string=>s.replace(/\\/g,'\\\\').replace(/\]/g,'\\]')
    let out='(;GM[1]FF[4]CA[UTF-8]AP[HMGO]RU[Chinese]SZ['+this.n+']KM['+this.komi+']PB['+esc(this.black)+']PW['+esc(this.white)+']PL['+(this.nodes[0].turn===1?'B':'W')+']'
    if(this.result) out+='RE['+esc(this.result)+']'
    for(let c=1;c<=2;c++){
      const ss=this.setup.filter((s:Move)=>s.c===c)
      if(ss.length) out+=(c===1?'AB':'AW')+ss.map((s:Move)=>'['+xy(s.p)+']').join('')
    }
    const stack:number[]=[0]
    while(stack.length){
      const id=stack.pop()!
      if(id<0){out+=id===-1?'(':')';continue}
      const a=this.nodes[id]
      if(id>0) out+=';'+(a.c===1?'B':'W')+'['+xy(a.p)+']'
      if(a.comment) out+='C['+esc(a.comment)+']'
      const cs=a.children
      if(cs.length===1) stack.push(cs[0])
      else for(let i=cs.length-1;i>=0;i--) stack.push(-2,cs[i],-1)
    }
    return out+')'
  }
}
function coord(s:string,n:number):number {
  if(s==='' || s==='tt') return -1
  const x=sg.indexOf(s[0]),y=sg.indexOf(s[1])
  if(s.length!==2 || x<0 || y<0 || x>=n || y>=n) throw Error('棋谱坐标无效')
  return y*n+x
}
export function parseSGF(text:string):Game {
  let i=text.indexOf('(')
  if(i<0) throw Error('无法识别 SGF')
  const stack:number[]=[]
  let g=new Game()
  let first=true
  while(i<text.length){
    const token=text[i++]
    if(token==='('){ stack.push(g.at);continue }
    if(token===')'){
      if(!stack.length) throw Error('棋谱括号不匹配')
      g.at=stack.pop()!
      if(!stack.length) break
      continue
    }
    if(token!==';') continue
    const props=new Map<string,string[]>()
    while(i<text.length && '();'.indexOf(text[i])<0){
      if(!/[A-Z]/.test(text[i])){i++;continue}
      let key=''
      while(i<text.length && /[A-Z]/.test(text[i])) key+=text[i++]
      const vals=props.get(key)??new Array<string>()
      while(i<text.length){
        while(i<text.length && /\s/.test(text[i])) i++
        if(text[i]!=='[') break
        i++
        let val=''
        while(i<text.length && text[i]!==']'){
          if(text[i]==='\\') i++
          if(i<text.length) val+=text[i++]
        }
        i++
        vals.push(val)
      }
      props.set(key,vals)
    }
    const value=(k:string,d:string):string=>props.get(k)?.[0]??d
    if(first){
      const n=Number(value('SZ','19'))
      let km=Number(value('KM','7.5'))
      // Fox stores Chinese komi in hundredths of a stone.
      if(km===375 && value('RU','Chinese').toLowerCase()==='chinese') km=7.5
      if([9,13,19].indexOf(n)<0) throw Error('仅支持 9、13、19 路')
      if(!Number.isFinite(km)||Math.abs(km)>100||!Number.isInteger(2*km)) throw Error('贴目无效')
      g=new Game(n,km)
      g.black=value('PB','黑棋')||'黑棋'
      g.white=value('PW','白棋')||'白棋'
      g.result=value('RE','')
      for(const k of ['AB','AW']){
        for(const s of props.get(k)??new Array<string>()){
          const p=coord(s,n),c=k==='AB'?1:2
          if(p<0 || g.cur().board[p]) throw Error('初始摆子无效')
          g.setup.push({p:p,c:c})
          g.cur().board[p]=c
        }
      }
      g.cur().turn=value('PL',Number(value('HA','0'))>1?'W':'B')==='W'?2:1
      first=false
    } else if(props.has('AB')||props.has('AW')||props.has('AE')) throw Error('暂不支持中途摆子')
    if(props.has('B')||props.has('W')){
      const c=props.has('B')?1:2
      if(g.nodes.length>=5000) throw Error('棋谱节点过多')
      if(!g.play(coord(value(c===1?'B':'W',''),g.n),c)) throw Error('非法着手，手数 '+(g.cur().depth+1))
    }
    if(props.has('C')) g.cur().comment=value('C','')
  }
  if(first||stack.length) throw Error('棋谱不完整')
  g.nodes.forEach((x:Position)=>{x.chosen=0})
  g.at=0
  return g
}



// Serialize in SGF preorder so the saved cursor survives reordering of sibling variations.
export interface Session {
  sgf:string
  cursor:number
  selected:number[]
  scores:Info[]
  model:number
  visits:number
}
function preorder(g:Game):number[] {
  const stack=[0]
  const result:number[]=[]
  while(stack.length){
    const id=stack.pop()!
    result.push(id)
    const cs=g.nodes[id].children
    for(let i=cs.length-1;i>=0;i--) stack.push(cs[i])
  }
  return result
}
export function snapshot(g:Game,model:number,visits:number):Session {
  const order=preorder(g)
  const scores:Info[]=[]
  for(const i of order){
    const v=g.nodes[i].stats
    scores.push({winrate:v?.winrate??0,scoreLead:v?.scoreLead??0,visits:v?.visits??0,best:v?.best,gap:v?.gap})
  }
  return {sgf:g.sgf(),cursor:order.indexOf(g.at),selected:order.map((i:number)=>g.nodes[i].chosen),scores:scores,model:model,visits:visits}
}
export function restore(session:Session):Game {
  const g=parseSGF(session.sgf)
  for(let i=0;i<g.nodes.length;i++){
    const pos=g.nodes[i]
    if(session.selected[i]>=0 && session.selected[i]<pos.children.length) pos.chosen=session.selected[i]
    if(session.scores[i]?.visits>0) pos.stats=session.scores[i]
  }
  if(g.nodes[session.cursor]) g.at=session.cursor
  return g
}



export const grades:string[]=['神之一手','好手','普通手','俗手','臭棋']
export const gradeColors:string[]=['#8050A2','#3A5CBC','#566E81','#AC6016','#B03F37']
export interface RatedMove {
  depth:number
  color:number
  grade:number
  name:string
  loss:number
  points:number
}
export function evaluation(report:Report,n:number,turn:number):Info {
  const root=report.rootInfo
  const first=report.moveInfos[0]
  const second=report.moveInfos[1]
  const result:Info={winrate:root.winrate,visits:root.visits,scoreLead:root.scoreLead}
  if(first) result.best=point(first.move,n)
  if(first && second && second.visits>=2 && first.visits>=2){
    result.gap=(first.winrate-second.winrate)*(turn===1?100:-100)
  }
  return result
}
export function rate(before:Info,after:Info,c:number,p:number,depth:number,n:number):RatedMove {
  const sign=c===1?1:-1
  const loss=Math.round((before.winrate-after.winrate)*sign*10000)/100
  const points=Math.round((before.scoreLead-after.scoreLead)*sign*100)/100
  let grade=2
  if(loss>=12 || points>=5) grade=4
  else if(loss>=5 || points>=2) grade=3
  else if(loss<=1.5 && points<=0.75){
    grade=before.best===p && (before.gap??0)>=5 ? 0 : 1
  }
  return {depth:depth,color:c,grade:grade,name:label(p,n),loss:loss,points:points}
}
export class Review {
  moves:RatedMove[]=[]
  counts:number[][]=[[0,0,0,0,0],[0,0,0,0,0],[0,0,0,0,0]]
  totals:number[]=[0,0,0]
  pending=0
  current=-1
  constructor(g:Game){
    for(const id of g.line()){
      const node=g.nodes[id]
      if(node.p<0) continue
      const a=g.nodes[node.parent].stats,b=node.stats
      if(!a || !b || a.visits<8 || b.visits<8){this.pending++;continue}
      const item=rate(a,b,node.c,node.p,node.depth,g.n)
      this.moves.push(item)
      this.counts[0][item.grade]++
      this.counts[node.c][item.grade]++
      this.totals[0]++
      this.totals[node.c]++
      if(id===g.at) this.current=item.grade
    }
  }
  share(side:number,grade:number):number {
    return this.totals[side] ? this.counts[side][grade]*100/this.totals[side] : 0
  }
  select(side:number,grade:number):RatedMove[] {
    return this.moves.filter((m:RatedMove)=>m.grade===grade && (side===0||m.color===side))
  }
}
