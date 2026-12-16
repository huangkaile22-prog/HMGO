import { readRecord } from './RecordFile'
import { StoneSound } from './StoneSound'
import { uiMaterial } from '@kit.ArkUI'
import { deviceInfo } from '@kit.BasicServicesKit'
import { skins, Skin, Texture, loadSkin, cover } from './Skin'
import { fileIo as fs, picker } from '@kit.CoreFileKit'
import { common } from '@kit.AbilityKit'
import engine from 'libentry.so'
import { Review, grades, gradeColors, RatedMove, evaluation, Game, Session, snapshot, restore, Position, Choice, Report, Query, Info, parseSGF, label, point } from './Game'
import { Options, marker, lettering, candidateRate } from './Options'
import { paint, chart } from './Paint'

const green='#315D4D'
const dark='#242822'
const gray='#716F65'
const paper='#F6F4EE'

interface Drop { depth:number; loss:number; color:string; name:string }
function pct(v:number):string { return (v*100).toFixed(1)+'%' }
function lead(v:number):string { return (v>=0?'黑':'白')+' +'+Math.abs(v).toFixed(1)+' 目' }
function write(path:string,data:string|ArrayBuffer):void {
  try {
    const f=fs.openSync(path,fs.OpenMode.CREATE|fs.OpenMode.READ_WRITE|fs.OpenMode.TRUNC)
    try { fs.writeSync(f.fd,data) } finally { fs.closeSync(f) }
  } catch(e){ throw Error("写入文件失败") }
}

@Entry
@Component
struct Index {
  private ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
  private board=new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private graph=new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private g=new Game()
  private timer:number=-1
  private saveTimer:number=-1
  private task=-1
  private files:string[]=['','']
  private queue:number[]=[]
  private ready=false
  private chartReady=false
  @StorageLink('activeHM') @Watch('lifecycle') active:boolean=true
  @StorageLink('insetTop') insetTop:number=0
  @StorageLink('insetBottom') insetBottom:number=0
  @State node:Position=this.g.cur()
  @State total:number=0
  @State title:string='黑棋  ·  白棋'
  @State boardSize:number=19
  @State komi:number=7.5
  @State data:Report|undefined=undefined
  @State stat:Info|undefined=undefined
  @State choices:Choice[]=[]
  @State branches:string[]=[]
  @State drops:Drop[]=[]
  @State status:string='正在准备本地模型'
  @State live:boolean=true
  @State batch:boolean=false
  @State area:boolean=false
  @State numbers:boolean=false
  @State settings:boolean=false
  @State model:number=0
  @State visits:number=128
  @State variation:number=-1
  @State pv:string[]=[]
  @State draft:string=''

  private hero=new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private texture:Texture|undefined=undefined
  private sequence=0
  private heroReady=false
  private installing=false
  private nativeGlass=false
  private gameExists=false
  @State home:boolean=true
  @State creating:boolean=false
  @State theme:number=0
  @State newSize:number=19
  @State newKomi:number=7.5
  @State newBlack:string=''
  @State newWhite:string=''
  @State hasRecord:boolean=false

  async chooseSkin(id:number):Promise<void>{
    const token=++this.sequence
    try {
      const next=await loadSkin(this.ctx.resourceManager,id)
      if(token!==this.sequence) return
      this.texture=next
      this.theme=id
      if(this.heroReady && this.home) cover(this.hero,next)
      if(!this.home) this.draw()
      write(this.ctx.filesDir+'/theme.txt',String(id))
    } catch(e) { this.toast('棋具载入失败') }
  }
  enter():void {
    this.creating=false
    this.home=false
    this.heroReady=false
    this.settings=false
    this.gameExists=true
    this.hasRecord=true
    this.refresh()
    if(this.timer===-1) this.timer=setInterval(()=>this.receive(),150)
    if(!this.installing){ this.installing=true;this.install() }
  }
  returnHome():void {
    this.stop()
    clearInterval(this.timer)
    this.timer=-1
    clearTimeout(this.saveTimer)
    this.save()
    this.ready=false
    this.chartReady=false
    this.home=true
    this.settings=false
  }
  onBackPress():boolean {
    if(this.creating){this.creating=false;return true}
    if(this.settings){this.finishSettings();return true}
    if(!this.home){
      if(this.pv.length){this.preview(-1);return true}
      this.returnHome()
      return true
    }
    return false
  }
  newGame():void {
    const game=new Game(this.newSize,this.newKomi)
    game.black=this.newBlack.trim()||'黑棋'
    game.white=this.newWhite.trim()||'白棋'
    this.replace(game)
  }

  aboutToAppear():void {
    if(deviceInfo.sdkApiVersion>=26){
      try { this.nativeGlass=uiMaterial.isImmersiveMaterialSupported() } catch(e) { this.nativeGlass=false }
    }
    let id=0
    try {
      const file=this.ctx.filesDir+'/theme.txt'
      if(fs.accessSync(file)) id=Number(fs.readTextSync(file))
    } catch(e) { id=0 }
    this.chooseSkin(skins[id]?id:0)
    try {
      const path=this.ctx.filesDir+'/session.json'
      if(fs.accessSync(path)) {
        const state=JSON.parse(fs.readTextSync(path)) as Session
        this.g=restore(state)
        this.gameExists=true
        this.hasRecord=true
        this.model=state.model
        this.visits=state.visits
      }
    } catch(e) { this.toast('上次棋谱读取失败') }
    this.loadOptions()
    this.sound.init(this.ctx.resourceManager)
    this.refresh()

  }
  aboutToDisappear():void {
    this.sound.release()
    clearInterval(this.timer)
    this.timer=-1
    clearTimeout(this.saveTimer)
    this.save()
    this.stop()
  }
  lifecycle():void {
    if(this.home) return
    if(this.active) this.start()
    else { this.stop();this.save() }
  }
  async install():Promise<void> {
    try {
      for(let i=0;i<2;i++){
        const name=i===0?'quick.bin.gz':'net.bin.gz'
        const path=this.ctx.filesDir+'/v1-'+name
        if(!fs.accessSync(path) || fs.statSync(path).size!==(i===0?3827339:38245488)){
          const bytes=await this.ctx.resourceManager.getRawFileContent(name)
          write(path,bytes.buffer)
        }
        this.files[i]=path
        if(this.model===i && this.timer!==-1) this.start()
      }
    } catch(e) { this.installing=false;this.status='模型准备失败，请检查存储空间' }
  }
  toast(msg:string):void { try { this.getUIContext().getPromptAction().showToast({message:msg}) } catch(e) { console.warn(msg) } }
  save():void {
    if(!this.gameExists) return
    try {
      const path=this.ctx.filesDir+'/session.json'
      write(path+'.tmp',JSON.stringify(snapshot(this.g,this.model,this.visits)))
      fs.renameSync(path+'.tmp',path)
    }
    catch(e){ this.toast('本地保存失败') }
  }
  scheduleSave():void {
    clearTimeout(this.saveTimer)
    this.saveTimer=setTimeout(()=>this.save(),500)
  }
  stop():void {
    if(this.task>=0) engine.submit('')
    this.task=-1
    this.batch=false
    this.queue=[]
    this.status='已暂停'
  }
  request(id:number):void {
    const q:Query={path:this.files[this.model],size:this.g.n,turn:this.g.nodes[id].turn,
      setup:this.g.setup,moves:this.g.moves(id),limit:this.batch?this.opts.reviewVisits:this.visits,komi:this.g.komi}
    this.task=id
    engine.submit(JSON.stringify(q))
    this.status=this.batch?'全盘分析  '+this.g.nodes[id].depth+' / '+this.total:'本地搜索中'
  }
  start():void {
    if(this.home) return
    this.stop()
    if(!this.live || !this.active) return
    if(!this.files[this.model]){this.status='正在准备本地模型';return}
    this.request(this.g.at)
  }
  review():void {
    if(this.batch){ this.start();return }
    if(!this.files[this.model] || !this.total){this.toast('请先落子或导入棋谱');return}
    this.stop()
    this.batch=true
    this.queue=this.g.line().filter((id:number)=>(this.g.nodes[id].stats?.visits??0)<this.opts.reviewVisits)
    this.advance()
  }
  advance():void {
    if(this.queue.length) this.request(this.queue.shift()!)
    else {
      this.start()
      this.toast('当前分支分析完成')
    }
  }
  receive():void {
    if(this.task<0) return
    const raw=engine.poll()
    if(!raw) return
    const r=JSON.parse(raw) as Report
    if(r.error){
      this.stop()
      this.status='分析失败'
      this.toast(r.error)
      return
    }
    const pos=this.g.nodes[this.task]
    r.moveInfos.sort((a:Choice,b:Choice)=>a.order-b.order)
    if(!pos.stats || pos.stats.visits<=r.rootInfo.visits){
      pos.stats=evaluation(r,this.g.n,pos.turn)
    }
    if(this.task===this.g.at){
      this.data=r
      this.stat=pos.stats
      this.choices=r.moveInfos.slice(0,this.opts.count)
    }
    this.updateGraph()
    this.draw()
    if(r.done){
      if(!this.batch || this.queue.length===0) this.scheduleSave()
      this.task=-1
      if(this.batch) this.advance()
      else this.status='分析完成'
    }
  }
  updateGraph():void {
    this.report=new Review(this.g)
    if(this.selectedGrade>=0 && this.gradePage*8>=this.report.counts[this.selectedSide][this.selectedGrade]) this.gradePage=0
    const out:Drop[]=[]
    for(const id of this.g.line()){
      const p=this.g.nodes[id]
      const prev=this.g.nodes[p.parent]?.stats
      if(!prev || !p.stats) continue
      const loss=(prev.winrate-p.stats.winrate)*(p.c===1?1:-1)
      if(loss>=this.opts.lossThreshold/100) out.push({depth:p.depth,loss:loss,color:p.c===1?'黑':'白',name:label(p.p,this.g.n)})
    }
    this.drops=out.sort((a:Drop,b:Drop)=>b.loss-a.loss).slice(0,8)
    if(this.chartReady) chart(this.graph,this.g,this.opts.lossThreshold)
  }
  draw():void {
    if(this.ready && this.texture) paint(this.board,this.g,this.data,this.area,this.numbers,this.pv,this.texture,this.opts)
  }
  refresh():void {
    this.node=this.g.cur()
    this.boardSize=this.g.n
    this.komi=this.g.komi
    this.title=this.g.black+'   ·   '+this.g.white+'   '+this.g.result
    this.total=this.g.line().length-1
    this.stat=this.node.stats
    this.choices=[]
    this.data=undefined
    this.variation=-1
    this.pv=[]
    this.draft=this.node.comment
    this.branches=this.node.children.map((id:number)=>label(this.g.nodes[id].p,this.boardSize))
    this.updateGraph()
    this.draw()
    this.start()
  }
  jump(i:number):void {
    const previous=this.g.cur().depth
    const path=this.g.line()
    this.g.at=path[Math.max(0,Math.min(path.length-1,i))]
    if(this.g.cur().depth>previous) this.ring()
    this.scheduleSave()
    this.refresh()
  }
  play(p:number):void {
    if(!this.g.play(p)){this.toast('此处不能落子');return}
    this.ring()
    this.refresh()
    this.scheduleSave()
  }
  tap(x:number,y:number):void {
    if(this.pv.length){this.preview(-1);return}
    const d=this.board.width/(this.boardSize+1.6)
    const a=Math.round(x/d-1.3),b=Math.round(y/d-1.3)
    if(a>=0 && b>=0 && a<this.boardSize && b<this.boardSize) this.play(b*this.boardSize+a)
  }
  preview(i:number):void {
    this.variation=i===this.variation?-1:i
    this.pv=this.variation<0?[]:this.choices[i].pv.slice(0,this.opts.previewLength)
    this.draw()
  }
  replace(g:Game,imported:boolean=false):void {
    const summary=g.n+' 路 · 共 '+(g.line().length-1)+' 手'
    const use=():void=>{
      this.selectedGrade=-1
      this.gradePage=0
      this.g=g
      this.enter()
      this.scheduleSave()
      if(imported) this.toast('棋谱已打开，'+summary+'，点下一手开始复盘')
    }
    if(this.g.nodes.length===1 && !this.g.setup.length && !this.node.comment){use();return}
    this.getUIContext().showAlertDialog({title:imported?'打开所选棋谱？':'替换当前棋谱？',message:(imported?summary+'。':'')+'未导出的变化和注释会被覆盖。',
      primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:imported?'打开':'替换',action:use}})
  }
  async open():Promise<void> {
    try {
      const pickerUI=new picker.DocumentViewPicker(this.ctx)
      const list=await pickerUI.select({maxSelectNumber:1})
      if(!list.length) return
      const content=await readRecord(list[0])
      const game=parseSGF(content)
      console.info('HMGO SGF parsed: '+(game.line().length-1)+' moves')
      this.replace(game,true)
    } catch(e){
      const err=e as Error
      const reason=err.message||'文件读取失败，请检查文件是否已下载到本机。'
      console.warn('HMGO SGF import failed')
      this.getUIContext().showAlertDialog({title:'无法打开棋谱',message:reason,confirm:{value:'知道了',action:()=>{}}})
    }
  }
  async exportGame():Promise<void> {
    try {
      const pickerUI=new picker.DocumentViewPicker(this.ctx)
      const list=await pickerUI.save({newFileNames:['HMGO-'+Date.now()+'.sgf']})
      if(list.length){ write(list[0],this.g.sgf());this.toast('棋谱已导出') }
    } catch(e){this.toast('导出未完成')}
  }
  resetScores():void {
    this.g.nodes.forEach((p:Position)=>{p.stats=undefined})
    this.refresh()
    this.scheduleSave()
  }

  @Builder
  chip(name:string,on:boolean,act:()=>void) {
    if(on){
      Button(name).height(36).padding({left:11,right:11}).fontSize(13).fontWeight(FontWeight.Medium)
        .fontColor(Color.White).backgroundColor(green).onClick(act)
    } else {
      Stack(){
        if(this.nativeGlass && deviceInfo.sdkApiVersion>=26){
          Row(){ Text(name).fontColor(dark).fontSize(13).fontWeight(FontWeight.Medium) }
            .height(36).borderRadius(18).padding({left:10,right:10})
            .systemMaterial(new uiMaterial.ImmersiveMaterial({style:uiMaterial.ImmersiveStyle.THIN,interactive:true,applyShadow:false}))
        } else {
          Text(name).fontSize(13).fontColor(dark).height(36).padding({left:10,right:10})
        }
      }.borderRadius(20).linearGradient({angle:172,colors:[['#F7FFFFFF',0],['#ABFFFFFF',1]]})
        .border({width:0.8,color:'#EFFFFFFF'}).shadow({radius:6,offsetY:2,color:'#142F2B18'}).onClick(act)
    }
  }
  @State opts:Options=new Options()
  private oldModel=0
  private oldVisits=128
  private oldKomi=7.5
  private oldReview=8
  private oldLive=true

  loadOptions():void {
    try {
      const path=this.ctx.filesDir+'/options.json'
      if(!fs.accessSync(path)) return
      const obj=JSON.parse(fs.readTextSync(path)) as Options
      if(obj.sound===undefined) obj.sound=true
      this.opts=obj
      this.model=obj.model
      this.visits=obj.visits
      this.live=obj.live
      this.numbers=obj.numbers
      this.area=obj.area
    } catch(e){this.toast('设置读取失败，使用默认值')}
  }
  storeOptions():void {
    this.opts.model=this.model
    this.opts.visits=this.visits
    this.opts.live=this.live
    this.opts.numbers=this.numbers
    this.opts.area=this.area
    try {
      const path=this.ctx.filesDir+'/options.json'
      write(path+'.tmp',JSON.stringify(this.opts))
      fs.renameSync(path+'.tmp',path)
    } catch(e){this.toast('设置保存失败')}
  }
  openSettings():void {
    this.oldModel=this.model
    this.oldVisits=this.visits
    this.oldKomi=this.komi
    this.oldReview=this.opts.reviewVisits
    this.oldLive=this.live
    this.heroReady=false
    this.ready=false
    this.chartReady=false
    this.settings=true
  }
  finishSettings():void {
    this.settings=false
    this.storeOptions()
    this.pv=[]
    this.variation=-1
    if(this.oldModel!==this.model || this.oldKomi!==this.komi){
      this.g.komi=this.komi
      this.resetScores()
      return
    }
    this.choices=this.data?.moveInfos.slice(0,this.opts.count)??[]
    this.updateGraph()
    if(this.batch && this.oldReview!==this.opts.reviewVisits){
      this.stop()
      this.review()
    } else if(this.oldVisits!==this.visits || this.oldLive!==this.live){
      this.start()
    }
    this.scheduleSave()
  }
  @Builder
  switchRow(name:string,value:boolean,change:(value:boolean)=>void){
    Row(){
      Text(name).fontSize(15).fontColor(dark)
      Blank()
      Toggle({type:ToggleType.Switch,isOn:value}).selectedColor(green).onChange(change)
    }.width('100%').height(43)
  }
  @Builder
  steps(name:string,values:number[],selected:number,change:(value:number)=>void){
    Row({space:5}){
      Text(name).fontSize(14).fontColor(dark).layoutWeight(1)
      ForEach(values,(v:number)=>{
        this.chip(String(v),selected===v,()=>change(v))
      },(v:number)=>String(v))
    }.width('100%').constraintSize({minHeight:42})
  }
  @Builder
  heading(name:string){
    Text(name).fontColor(green).fontSize(16).fontWeight(FontWeight.Bold).width('100%').margin({bottom:4})
  }
  @Builder
  controls(){
    Column(){
      Row(){
        Text('设置').fontColor(dark).fontSize(25).fontWeight(FontWeight.Bold)
        Blank()
        this.chip('完成',true,()=>this.finishSettings())
      }.width('100%').height(68).padding({left:21,right:18})
      Scroll(){
        Column({space:14}){
          Column({space:5}){
            Row(){
              Text('棋具').fontColor(green).fontSize(16).fontWeight(FontWeight.Bold)
              Blank()
              Text(skins[this.theme].name).fontSize(13).fontColor(gray)
            }.width('100%')
            this.skinStrip()
            this.switchRow('落子声音',this.opts.sound,(v:boolean)=>{this.opts.sound=v;if(v)this.sound.play(false)})
            this.switchRow('棋盘坐标',this.opts.coordinates,(v:boolean)=>{this.opts.coordinates=v})
            this.switchRow('星位',this.opts.stars,(v:boolean)=>{this.opts.stars=v})
            this.switchRow('标记最后一手',this.opts.lastMove,(v:boolean)=>{this.opts.lastMove=v})
            this.switchRow('显示手数',this.numbers,(v:boolean)=>{this.numbers=v})
          }.padding(16).backgroundColor(Color.White).borderRadius(22)
          Column({space:8}){
            this.heading('候选点')
            this.steps('最多显示',[1,3,5,8],this.opts.count,(v:number)=>{this.opts.count=v})
            Row({space:7}){
              Text('胜率视角').fontSize(15).fontColor(dark)
              Blank()
              this.chip('黑方',this.opts.perspective===0,()=>{this.opts.perspective=0})
              this.chip('行棋方',this.opts.perspective===1,()=>{this.opts.perspective=1})
            }.width('100%')
            this.steps('变化手数',[4,8,12,16],this.opts.previewLength,(v:number)=>{this.opts.previewLength=v})
            Row({space:6}){
              ForEach([0,1,2,3,4],(i:number)=>{
                Text(String(i+1)).fontSize(12).fontColor(lettering(i,5)).backgroundColor(marker(i,5))
                  .width(22).height(22).borderRadius(11).textAlign(TextAlign.Center)
              })
              Text('颜色越深，优先级越高').fontSize(12).fontColor(gray).layoutWeight(1)
            }.width('100%')
          }.padding(16).backgroundColor(Color.White).borderRadius(22)
          Column({space:8}){
            this.heading('本地分析')
            Row({space:6}){
              Text('模型').fontSize(15).fontColor(dark)
              Blank()
              this.chip('快速 B6',this.model===0,()=>{this.model=0})
              this.chip('深入 B10',this.model===1,()=>{this.model=1})
            }.width('100%')
            this.switchRow('实时分析',this.live,(v:boolean)=>{this.live=v})
            this.switchRow('形势判断',this.area,(v:boolean)=>{this.area=v})
            this.steps('单局面访问量',[32,128,512,2048],this.visits,(v:number)=>{this.visits=v})
            this.steps('全盘每手访问量',[8,16,32,64],this.opts.reviewVisits,(v:number)=>{this.opts.reviewVisits=v})
            this.steps('问题手阈值',[3,5,10,15],this.opts.lossThreshold,(v:number)=>{this.opts.lossThreshold=v})
            Text('当行棋方胜率下降达到所选百分点时，曲线标红并列入问题手。').fontSize(12).fontColor(gray).width('100%')
            if(!this.home){
              Row({space:12}){
                Text('当前棋谱贴目').fontColor(dark).fontSize(15)
                Blank()
                this.chip('−',false,()=>{this.komi=Math.max(-100,this.komi-0.5)})
                Text(String(this.komi)).fontColor(dark)
                this.chip('＋',false,()=>{this.komi=Math.min(100,this.komi+0.5)})
              }.width('100%')
            }
            Text('更换模型或调整贴目会清除当前棋谱的旧评估。').fontSize(12).fontColor(gray).width('100%')
          }.padding(16).backgroundColor(Color.White).borderRadius(22)
        }.width('100%').constraintSize({maxWidth:640}).padding({left:14,right:14,bottom:32})
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').height('100%').backgroundColor(paper)
  }
  private sound=new StoneSound()
  private pageScroll:Scroller=new Scroller()
  @State pressed:number=-1
  @State report:Review=new Review(this.g)
  @State selectedSide:number=0
  @State selectedGrade:number=-1
  @State gradePage:number=0
  @State explain:boolean=false

  ring():void {
    const cur=this.g.cur()
    if(!this.opts.sound || cur.p<0 || cur.parent<0) return
    this.sound.play(cur.caps[cur.c]>this.g.nodes[cur.parent].caps[cur.c])
  }
  locate(depth:number):void {
    this.jump(depth)
    this.pageScroll.scrollEdge(Edge.Top)
  }
  canNavigate(id:number):boolean {
    if(id<2) return this.node.depth>0
    if(id<4) return this.node.depth<this.total
    return true
  }
  @Builder
  navKey(id:number,name:string,icon:Resource,fn:()=>void){
    Button({type:ButtonType.Normal,stateEffect:true}){
      Column({space:1}){
        Image(icon).width(20).height(20).fillColor(this.pressed===id?'#FFFFFF':green)
        Text(name).fontSize(12).fontColor(this.pressed===id?'#FFFFFF':dark).fontWeight(FontWeight.Medium)
      }.justifyContent(FlexAlign.Center).width('100%').height('100%')
    }.height(50).layoutWeight(1).borderRadius(14).padding(0)
      .backgroundColor(this.pressed===id?green:Color.Transparent)
      .scale({x:this.pressed===id?0.91:1,y:this.pressed===id?0.91:1})
      .animation({duration:90,curve:Curve.EaseOut})
      .enabled(this.canNavigate(id)).opacity(this.canNavigate(id)?1:0.32)
      .onTouch((event:TouchEvent)=>{
        if(event.type===TouchType.Down) this.pressed=id
        if(event.type===TouchType.Up || event.type===TouchType.Cancel) this.pressed=-1
      }).onClick(fn)
  }
  @Builder
  playback(){
    Row({space:3}){
      this.navKey(0,'开局',$r('app.media.nav_start'),()=>this.jump(0))
      this.navKey(1,'上一手',$r('app.media.nav_prev'),()=>this.jump(this.node.depth-1))
      this.navKey(2,'下一手',$r('app.media.nav_next'),()=>this.jump(this.node.depth+1))
      this.navKey(3,'末手',$r('app.media.nav_end'),()=>this.jump(this.total))
      Divider().vertical(true).height(26).color('#DFE4DD')
      this.navKey(4,'停着',$r('app.media.nav_pass'),()=>this.play(-1))
    }.width('100%').padding(5).backgroundColor('#F5FFFFFF').borderRadius(19)
      .shadow({radius:7,offsetY:2,color:'#102B362A'})
  }
  modeOn(id:number):boolean {
    return id===0 ? this.live : id===1 ? this.area : this.numbers
  }
  @Builder
  modeSwitch(name:string,id:number,fn:(v:boolean)=>void){
    Row({space:4}){
      Text(name).fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.modeOn(id)?green:gray)
      Toggle({type:ToggleType.Switch,isOn:this.modeOn(id)}).selectedColor(green).switchPointColor(Color.White)
        .width(34).height(21).onChange(fn)
    }.height(38)
  }
  @Builder
  modes(){
    Row(){
      this.modeSwitch('实时分析',0,(v:boolean)=>{
        this.live=v
        this.storeOptions()
        if(!this.batch) this.start()
      })
      this.modeSwitch('形势',1,(v:boolean)=>{this.area=v;this.storeOptions();this.draw()})
      this.modeSwitch('手数',2,(v:boolean)=>{this.numbers=v;this.storeOptions();this.draw()})
    }.width('100%').padding({left:12,right:12,top:5,bottom:5}).backgroundColor('#FFFFFFFF')
      .borderRadius(17).justifyContent(FlexAlign.SpaceBetween)
  }
  @Builder
  sideButton(side:number,name:string){
    Button(name,{type:ButtonType.Normal}).fontSize(13).height(32).layoutWeight(1)
      .fontColor(this.selectedSide===side?Color.White:gray)
      .backgroundColor(this.selectedSide===side?green:Color.Transparent).borderRadius(13)
      .onClick(()=>{this.selectedSide=side;this.gradePage=0})
  }
  @Builder
  gradeLine(k:number){
    Button({type:ButtonType.Normal}){
      Row({space:8}){
        Text(grades[k]).fontColor(gradeColors[k]).fontSize(14).fontWeight(FontWeight.Medium).width(62)
        Progress({value:this.report.share(this.selectedSide,k),total:100,type:ProgressType.Linear})
          .color(gradeColors[k]).backgroundColor('#EEEFEA').style({strokeWidth:7}).layoutWeight(1)
        Text(this.report.counts[this.selectedSide][k]+' 手').fontSize(12).fontColor(gray).width(47).textAlign(TextAlign.End)
        Text(this.report.totals[this.selectedSide] ? this.report.share(this.selectedSide,k).toFixed(1)+'%':'—')
          .width(52).textAlign(TextAlign.End).fontColor(dark).fontSize(13).fontWeight(FontWeight.Medium)
        Text(this.selectedGrade===k?'−':'＋').width(14).fontSize(13).fontColor(gray)
      }.width('100%')
    }.backgroundColor(this.selectedGrade===k?'#F1F4EF':Color.Transparent).padding({left:5,right:5})
      .width('100%').height(39).borderRadius(9)
      .onClick(()=>{this.gradePage=0;this.selectedGrade=this.selectedGrade===k?-1:k})
  }
  @Builder
  moveList(k:number){
    Column({space:3}){
      if(!this.report.counts[this.selectedSide][k]){
        Text('已评着手中暂无此类').fontSize(13).fontColor(gray).margin(10)
      }
      ForEach(this.report.select(this.selectedSide,k).slice(this.gradePage*8,this.gradePage*8+8),(m:RatedMove)=>{
        Button({type:ButtonType.Normal}){
          Row(){
            Text('第 '+m.depth+' 手').width(78).fontColor(dark).fontSize(14)
            Text((m.color===1?'黑 ':'白 ')+m.name).fontSize(14).fontWeight(FontWeight.Bold).fontColor(dark)
            Blank()
            Text('胜率 '+(m.loss>0?'−':m.loss<0?'+':'')+Math.abs(m.loss).toFixed(1)+'%  ›')
              .fontColor(m.loss>0?gradeColors[4]:green).fontSize(13)
          }.width('100%')
        }.width('100%').height(38).borderRadius(9).padding({left:10,right:10})
          .backgroundColor(this.node.depth===m.depth?'#DFEBE4':'#F7F7F4').onClick(()=>this.locate(m.depth))
      },(m:RatedMove)=>m.depth+'-'+m.color+'-'+m.name+'-'+m.loss)
      if(this.report.counts[this.selectedSide][k]>8){
        Row(){
          Button('上页').fontSize(12).fontColor(green).backgroundColor('#EAF0EB').height(30)
            .enabled(this.gradePage>0).onClick(()=>{this.gradePage--})
          Blank()
          Text((this.gradePage+1)+' / '+Math.ceil(this.report.counts[this.selectedSide][k]/8)).fontSize(12).fontColor(gray)
          Blank()
          Button('下页').fontSize(12).fontColor(green).backgroundColor('#EAF0EB').height(30)
            .enabled((this.gradePage+1)*8<this.report.counts[this.selectedSide][k]).onClick(()=>{this.gradePage++})
        }.width('100%').margin({top:6})
      }
    }.width('100%').padding({top:3,bottom:6})
  }
  @Builder
  reviewPanel(){
    Column({space:8}){
      Row(){
        Text('着手评价').fontSize(18).fontWeight(FontWeight.Bold).fontColor(dark)
        Blank()
        Button(this.batch?'停止分析':'全盘分析').height(35).fontSize(14)
          .backgroundColor(this.batch?'#A44837':green).onClick(()=>this.review())
      }.width('100%')
      Row(){
        this.sideButton(0,'全部')
        this.sideButton(1,'黑棋')
        this.sideButton(2,'白棋')
      }.padding(3).width('100%').borderRadius(15).backgroundColor('#EEF0EB')
      Row(){
        Text('已评 '+this.report.totals[this.selectedSide]+' 手').fontSize(13).fontColor(gray)
        Blank()
        Text(this.batch?this.status:'全盘待评 '+this.report.pending+' 手').fontSize(12).fontColor(green)
      }.width('100%')
      Column(){
        ForEach([0,1,2,3,4],(k:number)=>{
          this.gradeLine(k)
          if(this.selectedGrade===k){ this.moveList(k) }
        })
      }.width('100%')
      Divider().color('#E8EAE6')
      Row(){
        Text('点类别展开，再点手数回到棋盘').fontSize(12).fontColor(gray)
        Blank()
        Text(this.explain?'收起':'评价规则').fontColor(green).fontSize(13).padding(5).onClick(()=>{this.explain=!this.explain})
      }.width('100%')
      if(this.explain){
        Text('按行棋方落子前后的胜率和目差估算。胜率损失 ≥12 个百分点或损失 ≥5 目为臭棋，≥5 个百分点或 ≥2 目为俗手。两项损失均不超过 1.5 个百分点和 0.75 目为好手，其中命中首选且领先次选至少 5 个百分点为神之一手。其余为普通手。前后局面均需至少 8 次访问，停着不计。低访问量时评价容易变化。')
          .fontSize(13).lineHeight(21).fontColor(gray).width('100%')
      }
    }.width('100%').padding(14).backgroundColor(Color.White).borderRadius(18)
  }

  @Builder
  boardPanel() {
    Column({space:9}){
      Row(){
        Text(this.title).fontColor(dark).fontSize(15).fontWeight(FontWeight.Bold).layoutWeight(1)
          .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
        Text(this.boardSize+' 路  ·  贴 '+this.komi+' 目').fontSize(12).fontColor(gray)
      }.width('100%')
      if(!this.pv.length){
        Row({space:4}){
          Text(this.opts.perspective===1 && this.node.turn===2?'白方胜率':'黑方胜率').fontColor(dark).fontSize(12)
          Blank()
          Text('优先').fontSize(11).fontColor(gray)
          ForEach([0,1,2,3,4],(i:number)=>{
            Row(){}.width(13).height(7).borderRadius(3).backgroundColor(marker(i,5))
          })
          Text('备选').fontSize(11).fontColor(gray)
        }.width('100%')
      }
      Canvas(this.board).width('100%').aspectRatio(1).borderRadius(12).clip(true)
        .onReady(()=>{this.ready=true;this.draw()})
        .onClick((e:ClickEvent)=>this.tap(e.x,e.y))
      Row(){
        Text((this.node.turn===1?'● 黑':'○ 白')+'棋行棋').fontSize(14).fontWeight(FontWeight.Bold).fontColor(dark)
        if(this.report.current>=0){
          Text(grades[this.report.current]).fontSize(13).fontWeight(FontWeight.Bold)
            .fontColor(gradeColors[this.report.current]).backgroundColor('#FFFFFFFF').borderRadius(10)
            .padding({left:9,right:9,top:3,bottom:3})
        } else {
          Text(this.node.depth>0 && this.node.p>=0?'待评价':'黑提 '+this.node.caps[1]+'   白提 '+this.node.caps[2]).fontColor(gray).fontSize(13)
        }
        Text('第 '+this.node.depth+' / '+this.total+' 手').fontSize(14).fontColor(dark)
      }.width('100%').justifyContent(FlexAlign.SpaceBetween)
      this.playback()
      if(this.branches.length>1){
        Flex({wrap:FlexWrap.Wrap}){
          ForEach(this.branches,(s:string,i:number)=>{
            this.chip((i===0?'主线 ':'分支 ')+s,this.node.chosen===i,()=>{
              this.node.chosen=i
              this.jump(this.node.depth+1)
            })
          },(s:string,i:number)=>s+i)
        }
      }
      if(this.pv.length){
        Row(){
          Text('变化  '+this.pv.join('  ')).layoutWeight(1).fontSize(13).fontColor(dark)
          this.chip('试下首手',false,()=>this.play(point(this.pv[0],this.boardSize)))
          this.chip('退出',true,()=>this.preview(-1))
        }.width('100%')
      }
    }.width('100%').margin({bottom:14})
  }
  @Builder
  analysisPanel() {
    Column({space:12}){
      this.modes()
      this.reviewPanel()
      Column({space:10}){
        Row(){
          Text('黑胜率').fontColor(gray).fontSize(13)
          Blank()
          Text(this.status).fontSize(12).fontColor(green)
        }.width('100%')
        Row(){
          Text(this.stat?pct(this.stat.winrate):'—').fontSize(30).fontWeight(FontWeight.Bold).fontColor(dark)
          Blank()
          Text(this.stat?lead(this.stat.scoreLead):'等待评估').fontSize(16).fontColor(dark)
          Text('  /  '+(this.stat?.visits??0)+' 访问').fontSize(12).fontColor(gray)
        }.width('100%')
        Progress({value:(this.stat?.winrate??0.5)*100,total:100,type:ProgressType.Linear})
          .style({strokeWidth:8}).color('#193A37').backgroundColor('#E3E8E2').width('100%')
        if(this.choices.length){
          Row(){
            Text('候选点').layoutWeight(1).fontColor(dark).fontSize(14)
            Text(this.opts.perspective===1 && this.node.turn===2?'白胜率':'黑胜率').width('24%').fontColor(dark).fontSize(13)
            Text('目差').width('30%').fontColor(dark).fontSize(13)
            Text('访问').width('16%').fontColor(dark).fontSize(13).textAlign(TextAlign.End)
          }.width('100%')
          ForEach(this.choices,(m:Choice,i:number)=>{
            Row(){
              Text(String(i+1)).fontSize(12).fontColor(lettering(i,this.choices.length)).backgroundColor(marker(i,this.choices.length))
                .width(21).height(21).borderRadius(11).textAlign(TextAlign.Center)
              Text(' '+label(point(m.move,this.boardSize),this.boardSize)).layoutWeight(1).fontColor(dark).fontSize(14).fontWeight(FontWeight.Bold)
              Text(pct(candidateRate(m.winrate,this.node.turn,this.opts.perspective))).width('24%').fontColor(dark).fontSize(13)
              Text(lead(m.scoreLead)).width('30%').fontColor(dark).fontSize(13)
              Text(String(m.visits)).width('16%').fontColor(dark).fontSize(13).textAlign(TextAlign.End)
            }.height(34).width('100%').borderRadius(6)
              .backgroundColor(this.variation===i?'#E2F1EA':Color.Transparent)
              .onClick(()=>this.preview(i))
          },(m:Choice,i:number)=>i+'-'+this.opts.perspective+'-'+this.choices.length+JSON.stringify(m))
          Text('深色优先，点击候选行预览变化。').fontSize(12).fontColor(gray).width('100%')
        }
        if(this.area){
          Text('方块越大，归属越明确。黑白分别表示双方预计控制的区域。').fontSize(12).fontColor(gray)
        }
      }.padding(14).backgroundColor(Color.White).borderRadius(16)
      Column({space:10}){
        Row(){
          Text('胜率走势').fontWeight(FontWeight.Bold).fontColor(dark)
          Blank()
          Text('黑方  ·  点击跳转').fontSize(12).fontColor(gray)
        }.width('100%')
        Canvas(this.graph).height(90).width('100%')
          .onReady(()=>{this.chartReady=true;this.updateGraph()})
          .onClick((e:ClickEvent)=>this.locate(Math.round(this.total*(e.x-3)/(this.graph.width-6))))
        Slider({value:this.node.depth,min:0,max:Math.max(1,this.total),step:1})
          .selectedColor(green).blockColor(dark).enabled(this.total>0)
          .onChange((v:number,mode:SliderChangeMode)=>{
            if(mode===SliderChangeMode.End || mode===SliderChangeMode.Click) this.jump(v)
          })
        if(this.drops.length){
          Text('问题手  ·  胜率损失').fontColor(dark).fontWeight(FontWeight.Bold).width('100%')
          ForEach(this.drops,(d:Drop)=>{
            Row(){
              Text('第 '+d.depth+' 手   '+d.color+' '+d.name).fontSize(14).fontColor(dark)
              Blank()
              Text('−'+(d.loss*100).toFixed(1)+' 个百分点  ›').fontColor('#B5472F').fontSize(14)
            }.height(32).width('100%').onClick(()=>this.locate(d.depth))
          },(d:Drop)=>JSON.stringify(d))
        } else {
          Text('全盘分析后，这里会列出胜率下降至少 '+this.opts.lossThreshold+' 个百分点的着手。').fontColor(gray).fontSize(12)
        }
      }.padding(14).backgroundColor(Color.White).borderRadius(16)
      TextArea({text:this.draft,placeholder:'为当前局面添加注释…'}).backgroundColor(Color.White)
        .fontSize(14).fontColor(dark).height(95).onChange((v:string)=>{
          this.draft=v
          this.g.cur().comment=v
          this.scheduleSave()
        })
    }.width('100%')
  }
  @Builder
  workspace(){
    Column(){
      Row({space:7}){
        this.chip('‹  首页',false,()=>this.returnHome())
        Blank()
        this.chip('导入',false,()=>{this.open()})
        this.chip('导出',false,()=>{this.exportGame()})
        this.chip('设置',false,()=>this.openSettings())
      }.width('100%').height(62).padding({left:14,right:14})
      Scroll(this.pageScroll){
        Column(){

          GridRow({columns:12,gutter:{x:18,y:0},breakpoints:{value:['740vp'],reference:BreakpointsReference.ComponentSize}}){
            GridCol({span:{xs:12,sm:7,md:7,lg:7,xl:7,xxl:7}}){this.boardPanel()}
            GridCol({span:{xs:12,sm:5,md:5,lg:5,xl:5,xxl:5}}){this.analysisPanel()}
          }
        }.width('100%').constraintSize({maxWidth:1300}).padding({left:12,right:12,bottom:28})
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').height('100%').backgroundColor(paper)
      
      
  }

  @Builder
  actionLabel(opening:boolean){
    Image(opening?$r('app.media.folder'):$r('app.media.plus')).width(22).height(22)
    Text(opening?'打开棋谱':'新建棋谱').fontSize(16).fontWeight(FontWeight.Medium).fontColor(dark)
  }
  @Builder
  homeButton(opening:boolean){
    Stack(){
      if(this.nativeGlass && deviceInfo.sdkApiVersion>=26){
        Row({space:8}){ this.actionLabel(opening) }
          .justifyContent(FlexAlign.Center).height('100%').width('100%').borderRadius(27)
          .systemMaterial(new uiMaterial.ImmersiveMaterial({style:uiMaterial.ImmersiveStyle.THIN,
            interactive:true,applyShadow:false,colorInvert:false}))
      } else {
        Row({space:8}){ this.actionLabel(opening) }.justifyContent(FlexAlign.Center).width('100%').height('100%')
      }
    }.height(54).layoutWeight(1).borderRadius(27).backdropBlur(24)
      .linearGradient({angle:174,colors:[['#F0FFFFFF',0],['#B9FFFBF3',0.46],['#A9F5EFE0',0.82],['#DAFFFFFF',1]]})
      .border({width:1,color:'#EDFFFFFF'}).shadow({radius:12,offsetY:4,color:'#4020170B'})
      .onClick(()=>this.homeAction(opening))
  }
  homeAction(opening:boolean):void {
    if(opening) { this.open();return }
    this.newSize=19
    this.newKomi=7.5
    this.newBlack=''
    this.newWhite=''
    this.creating=true
  }
  @Builder
  skinStrip(){
    Scroll(){
      Row({space:11}){
        ForEach(skins,(s:Skin,i:number)=>{
          Column({space:7}){
            Stack(){
              Image($rawfile(s.file('board'))).sourceSize({width:260,height:210}).width('100%').height('100%').objectFit(ImageFit.Cover)
              Row(){
                Image($rawfile(s.file('black'))).width(33).height(33).translate({x:2,y:-4})
                  .shadow({radius:3,offsetY:2,color:'#4C301B09'})
                Image($rawfile(s.file('white'))).width(33).height(33).translate({x:-2,y:4})
                  .shadow({radius:3,offsetY:2,color:'#4C301B09'})
              }
            }.width(84).height(66).borderRadius(15).clip(true)
              .outline({width:this.theme===i?2:0,color:green,radius:16}).margin(3)
            Text(s.name).fontSize(13).fontColor(this.theme===i?green:gray)
              .fontWeight(this.theme===i?FontWeight.Bold:FontWeight.Regular)
          }.onClick(()=>this.chooseSkin(i))
        },(s:Skin)=>s.key)
      }.padding({top:3,bottom:10})
    }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
  }
  @Builder
  landing(){
    Scroll(){
      Column(){
        Row({space:8}){
          Stack(){
            Row(){}.width(21).height(21).borderRadius(11).backgroundColor(dark).translate({x:-6,y:-4})
            Row(){}.width(21).height(21).borderRadius(11).backgroundColor('#FFFDF9').border({width:0.8,color:'#AEAA9F'}).translate({x:6,y:4})
          }.width(34).height(34)
          Text('HMGO').fontColor(dark).fontWeight(FontWeight.Bold).fontSize(29).letterSpacing(0.6)
          Blank()
          this.chip('设置',false,()=>this.openSettings())
        }.width('100%').height(78)
        Stack({alignContent:Alignment.Bottom}){
          Canvas(this.hero).width('100%').height('100%').onReady(()=>{
            this.heroReady=true
            if(this.texture) cover(this.hero,this.texture)
          })
          Row({space:12}){
            this.homeButton(true)
            this.homeButton(false)
          }.width('100%').padding(16)
        }.width('100%').aspectRatio(1.15).constraintSize({maxHeight:410}).borderRadius(28).clip(true)
          .backgroundColor('#D2B686')
        if(this.hasRecord){
          Row({space:14}){
            Column({space:6}){
              Text('继续复盘').fontColor(green).fontSize(13).fontWeight(FontWeight.Medium)
              Text(this.title.trim()).fontSize(20).fontColor(dark).fontWeight(FontWeight.Medium)
                .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
              Text(this.boardSize+' 路    第 '+this.node.depth+' / '+this.total+' 手    贴 '+this.komi+' 目')
                .fontSize(13).fontColor(gray)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Text('›').fontColor('#FFFFFF').fontSize(28).textAlign(TextAlign.Center)
              .height(44).width(44).backgroundColor(green).borderRadius(22)
          }.width('100%').padding({top:26,bottom:22,left:4,right:4}).onClick(()=>this.enter())
          Divider().color('#24282220')
        }
      }.width('100%').constraintSize({maxWidth:680}).padding({left:18,right:18,bottom:28})
    }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
  }
  @Builder
  createPage(){
    Scroll(){
      Column({space:20}){
        Row(){
          this.chip('取消',false,()=>{this.creating=false})
          Blank()
          Text('新建棋谱').fontColor(dark).fontSize(21).fontWeight(FontWeight.Bold)
          Blank()
          this.chip('创建',true,()=>this.newGame())
        }.width('100%').height(72)
        Column({space:16}){
          ForEach([1,2],(c:number)=>{
            Row({space:12}){
              Image($rawfile(skins[this.theme].file(c===1?'black':'white'))).width(30).height(30)
                .shadow({color:'#45231D10',offsetY:2,radius:4})
              TextInput({text:c===1?this.newBlack:this.newWhite,placeholder:c===1?'黑方姓名':'白方姓名'})
                .backgroundColor(Color.Transparent).fontSize(16).fontColor(dark).layoutWeight(1).maxLength(32)
                .onChange((v:string)=>{if(c===1)this.newBlack=v;else this.newWhite=v})
            }.width('100%')
            if(c===1){ Divider().color('#20282220') }
          })
        }.padding(18).backgroundColor('#CCFFFFFF').borderRadius(24)
        Row({space:10}){
          Text('棋盘').fontSize(16).fontColor(dark)
          Blank()
          ForEach([9,13,19],(n:number)=>{
            this.chip(n+' 路',this.newSize===n,()=>{this.newSize=n})
          })
        }.width('100%')
        Row({space:12}){
          Text('贴目').fontSize(16).fontColor(dark)
          Blank()
          this.chip('−',false,()=>{this.newKomi=Math.max(-100,this.newKomi-0.5)})
          Text(String(this.newKomi)).fontColor(dark).width(52).textAlign(TextAlign.Center)
          this.chip('＋',false,()=>{this.newKomi=Math.min(100,this.newKomi+0.5)})
        }.width('100%')
        Text('中国规则，黑先。').fontSize(13).fontColor(gray).width('100%')
      }.width('100%').constraintSize({maxWidth:600}).padding({left:20,right:20})
    }.width('100%').height('100%').align(Alignment.Top)
  }
  build(){
    if(this.settings){ this.controls() }
    else if(this.home){
      Column(){
        if(this.creating){ this.createPage() }
        else { this.landing() }
      }.width('100%').height('100%').backgroundColor(paper)
        
    } else { this.workspace() }
  }
}






