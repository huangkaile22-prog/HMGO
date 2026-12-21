import { Scan } from './Scan'
import { readRecord } from './RecordFile'
import { StoneSound } from './StoneSound'
import { uiMaterial } from '@kit.ArkUI'
import { deviceInfo } from '@kit.BasicServicesKit'
import { skins, Skin, Texture, loadSkin, cover } from './Skin'
import { fileIo as fs, picker } from '@kit.CoreFileKit'
import { common, ConfigurationConstant } from '@kit.AbilityKit'
import engine from 'libentry.so'
import { GridLayout, Review, grades, RatedMove, evaluation, Game, Session, snapshot, restore, Position, Choice, Report, Query, Info, parseSGF, label, point } from './Game'
import { Options, swatch, buttonColor, marker, lettering, candidateRate } from './Options'
import { paint, chart } from './Paint'

const palette:string[]=['#A3445C','#98501E','#4E52A4','#305EA2','#353343']
const tones:string[]=['樱绯','琥珀','藤紫','靛蓝','墨色']
interface SavedGame {
  file:string
  name:string
  detail:string
  updated:number
  pinned:boolean
}
interface Archive { info:SavedGame; state:Session }
function recent(a:SavedGame,b:SavedGame):number {
  return a.pinned===b.pinned?b.updated-a.updated:(a.pinned?-1:1)
}

class LightSurface implements AttributeModifier<CommonAttribute> {
  private interactive:boolean
  constructor(interactive:boolean=false){this.interactive=interactive}
  applyNormalAttribute(a:CommonAttribute):void {
    if(deviceInfo.sdkApiVersion>=26 && uiMaterial.isImmersiveMaterialSupported()){
      a.systemMaterial(new uiMaterial.ImmersiveMaterial({
        style:this.interactive?uiMaterial.ImmersiveStyle.THIN:uiMaterial.ImmersiveStyle.REGULAR,
        colorInvert:false,interactive:this.interactive,applyShadow:true,lightEffect:{color:'#FFF4ED'}
      }))
    } else {
      a.backgroundBlurStyle(BlurStyle.Thin)
    }
  }
}

interface Drop { depth:number; loss:number; color:string; name:string }
function pct(v:number):string { return (v*100).toFixed(1)+'%' }
function lead(v:number):string { return (v>=0?'黑':'白')+' +'+Math.abs(v).toFixed(1)+' 目' }
function write(path:string,data:string|ArrayBuffer):void {
  try {
    const f=fs.openSync(path,fs.OpenMode.CREATE|fs.OpenMode.READ_WRITE|fs.OpenMode.TRUNC)
    try { fs.writeSync(f.fd,data) } finally { fs.closeSync(f) }
  } catch(e){ throw Error("写入文件失败") }
}

// Keep selection in the parent. Stable ForEach items read a reactive property
// instead of closing over a by-value @Builder argument from the first render.
@Component
struct ChoiceRow {
  title:string=''
  values:number[]=[]
  labels:string[]=[]
  @Prop selected:number
  choose:(value:number)=>void=()=>{}

  @Prop accent:string
  private trackWidth:number=0
  private surface=new LightSurface(true)
  slide(e:GestureEvent):void {
    if(!this.trackWidth || !e.fingerList.length) return
    const i=Math.max(0,Math.min(this.values.length-1,Math.floor(e.fingerList[0].localX*this.values.length/this.trackWidth)))
    if(this.values[i]!==this.selected) this.choose(this.values[i])
  }
  build(){
    Column({space:7}){
      Row(){
        Text(this.title).fontSize(14).fontColor($r('app.color.ink')).fontWeight(FontWeight.Medium)
        Blank()
        Text(this.selected<0?'自定义':this.labels[this.values.indexOf(this.selected)]??String(this.selected)).fontSize(13).fontColor($r('app.color.muted'))
      }.width('100%')
      Stack({alignContent:Alignment.Start}){
        Row().opacity(this.selected<0?0:1).height(38).width((100/this.values.length)+'%').borderRadius(19)
          .backgroundColor(this.accent).attributeModifier(this.surface).border({width:1,color:$r('app.color.edge')})
          .translate({x:(100*this.values.indexOf(this.selected))+'%'})
          .animation({duration:180,curve:Curve.EaseOut})
        Row(){
          ForEach(this.values,(v:number,i:number)=>{
            Button(this.labels[i]??String(v)).id(this.title+'-'+String(v))
              .height(40).layoutWeight(1).padding(0).fontSize(14).fontWeight(FontWeight.Medium)
              .fontColor(this.selected===v?Color.White:$r('app.color.ink')).backgroundColor(Color.Transparent)
              .accessibilityText(this.title+' '+(this.labels[i]??String(v))+(this.selected===v?' 已选中':''))
              .onClick(()=>this.choose(v))
          },(v:number)=>String(v))
        }.width('100%')
      }.width('100%').height(40).backgroundColor($r('app.color.inset')).borderRadius(21).attributeModifier(this.surface).onAreaChange((_:Area,a:Area)=>{this.trackWidth=Number(a.width)})
        .parallelGesture(PanGesture({direction:PanDirection.Horizontal,distance:4})
          .onActionStart((e:GestureEvent)=>this.slide(e)).onActionUpdate((e:GestureEvent)=>this.slide(e)))
    }.width('100%').padding({bottom:8})
  }
}

@Component
struct PreferenceSwitch {
  title:string=''
  @Prop enabledValue:boolean
  @Prop tint:ResourceColor
  updateValue:(v:boolean)=>void=()=>{}
  build(){
    Row(){
      Text(this.title).fontSize(15).fontColor($r('app.color.ink'))
        .layoutWeight(1).height(48).onClick(()=>this.updateValue(!this.enabledValue))
      Toggle({type:ToggleType.Switch,isOn:this.enabledValue}).id(this.title)
        .selectedColor(this.tint).accessibilityText(this.title)
        .onChange((checked:boolean)=>this.updateValue(checked))
    }.width('100%').height(48)
  }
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
  @State node:Position=this.g.cur()
  @State total:number=0
  @State title:string='黑棋  ·  白棋'
  @State localView:boolean=false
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
  @State about:boolean=false
  @State needsPrivacy:boolean=true
  @StorageLink('darkHM') darkHM:boolean=false
  @State accent:string=palette[0]
  private glass=new LightSurface()
  private touchGlass=new LightSurface(true)
  @State actual:string=''
  @State actualPoint:number=-2
  @State actualSide:number=0
  private policyVersion:string='1.1-photo'
  private publisher:string='黄开乐'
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
  @State wide:boolean=false
  @State home:boolean=true
  @State scanning:boolean=false
  @State creating:boolean=false
  @State theme:number=0
  @State newSize:number=19
  @State newKomi:number=7.5
  @State newBlack:string=''
  @State newWhite:string=''
  @State records:SavedGame[]=[]
  private currentFile:string=''
  private recordList:ListScroller=new ListScroller()
  private entryInfo(file:string,g:Game,pinned:boolean):SavedGame {
    return {file:file,name:g.black+'  ·  '+g.white,updated:Date.now(),pinned:pinned,
      detail:g.sizeText()+' 路    第 '+g.cur().depth+' / '+(g.line().length-1)+' 手'}
  }
  private readEntry(file:string):Archive {
    const raw=fs.readTextSync(this.ctx.filesDir+'/'+file)
    const data=JSON.parse(raw) as Archive
    if(data.info && data.state) {
      data.info.file=file
      return data
    }
    const old=JSON.parse(raw) as Session
    const info=this.entryInfo(file,restore(old),false)
    info.updated=fs.statSync(this.ctx.filesDir+'/'+file).mtime*1000
    return {info:info,state:old}
  }
  private persist(info:SavedGame,state:Session):void {
    const path=this.ctx.filesDir+'/'+info.file
    const archive:Archive={info:info,state:state}
    write(path+'.tmp',JSON.stringify(archive))
    fs.renameSync(path+'.tmp',path)
    this.records=[info,...this.records.filter((r:SavedGame)=>r.file!==info.file)].sort(recent)
  }
  private loadHistory():void {
    const rows:SavedGame[]=[]
    for(const file of fs.listFileSync(this.ctx.filesDir)){
      if(file!=='session.json' && !/^game-[0-9]+[.]json$/.test(file)) continue
      try {rows.push(this.readEntry(file).info)} catch(e){this.toast('有棋谱无法读取，已保留原文件')}
    }
    this.records=rows.sort(recent)
  }
  resumeRecord(row:SavedGame):void {
    try {
      const state=this.readEntry(row.file).state
      const g=restore(state)
      this.currentFile=row.file
      this.selectedGrade=-1
      this.gradePage=0
      this.g=g
      this.enter()
    } catch(e){this.toast('棋谱读取失败')}
  }
  togglePin(row:SavedGame):void {
    this.recordList.closeAllSwipeActions()
    try {
      const entry=this.readEntry(row.file)
      entry.info.pinned=!row.pinned
      this.persist(entry.info,entry.state)
    } catch(e){this.toast('更新置顶失败')}
  }
  deleteRecord(row:SavedGame):void {
    this.recordList.closeAllSwipeActions()
    this.getUIContext().showAlertDialog({title:'删除这条复盘？',message:row.name+' · '+row.detail+'。未导出的变化和注释将一并删除，不影响原始 SGF。',
      primaryButton:{value:'取消',action:()=>{}},secondaryButton:{value:'删除',action:()=>{
        try {
          fs.unlinkSync(this.ctx.filesDir+'/'+row.file)
          this.records=this.records.filter((r:SavedGame)=>r.file!==row.file)
        } catch(e){this.toast('删除失败')}
      }}})
  }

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
    this.scanning=false
    this.creating=false
    this.home=false
    this.heroReady=false
    this.settings=false
    this.gameExists=true
    this.refresh()
    if(this.timer===-1) this.timer=setInterval(()=>this.receive(),150)
    if(!this.installing){ this.installing=true;this.install() }
  }
  returnHome():void {
    this.stop()
    clearInterval(this.timer)
    this.timer=-1
    clearTimeout(this.saveTimer)
    if(!this.save()){this.timer=setInterval(()=>this.receive(),150);this.start();return}
    this.currentFile=''
    this.gameExists=false
    this.ready=false
    this.chartReady=false
    this.home=true
    this.settings=false
  }
  onBackPress():boolean {
    if(this.about){this.about=false;return true}
    if(this.scanning){this.scanning=false;return true}
    if(this.creating){this.creating=false;return true}
    if(this.settings && this.section){this.section=0;return true}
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
    const file=this.ctx.filesDir+'/privacy.txt'
    try {
      if(fs.accessSync(file) && fs.readTextSync(file)===this.policyVersion) this.beginSession()
    } catch(e){ this.needsPrivacy=true }
  }
  acceptPrivacy():void {
    const file=this.ctx.filesDir+'/privacy.txt'
    try {
      write(file+'.tmp',this.policyVersion)
      fs.renameSync(file+'.tmp',file)
    } catch(e){
      this.toast('未能保存选择，请重试')
      return
    }
    this.beginSession()
  }
  beginSession():void {
    if(!this.needsPrivacy) return
    this.needsPrivacy=false
    if(deviceInfo.sdkApiVersion>=26){
      try { this.nativeGlass=uiMaterial.isImmersiveMaterialSupported() } catch(e) { this.nativeGlass=false }
    }
    let id=0
    try {
      const file=this.ctx.filesDir+'/theme.txt'
      if(fs.accessSync(file)) id=Number(fs.readTextSync(file))
    } catch(e) { id=0 }
    this.chooseSkin(skins[id]?id:0)
    try {this.loadHistory()} catch(e){this.toast('无法载入复盘记录')}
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
  save():boolean {
    if(!this.gameExists || !this.currentFile) return true
    try {
      const old=this.records.find((r:SavedGame)=>r.file===this.currentFile)
      this.persist(this.entryInfo(this.currentFile,this.g,old?.pinned??false),snapshot(this.g,this.model,this.visits))
      return true
    } catch(e){this.toast('本地保存失败，请导出棋谱');return false}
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
    const q:Query={path:this.files[this.model],size:this.g.n,height:this.g.h,turn:this.g.nodes[id].turn,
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
      pos.stats=evaluation(r,this.g.n,pos.turn,this.g.h)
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
      if(loss>=this.opts.lossThreshold/100) out.push({depth:p.depth,loss:loss,color:p.c===1?'黑':'白',name:label(p.p,this.g.n,this.opts.coordinateStyle,this.g.h)})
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
    this.localView=this.g.cropped
    this.komi=this.g.komi
    this.title=this.g.black+'   ·   '+this.g.white+'   '+this.g.result
    this.total=this.g.line().length-1
    this.stat=this.node.stats
    this.choices=[]
    this.data=undefined
    this.variation=-1
    this.pv=[]
    this.draft=this.node.comment
    const recorded=this.g.recorded()
    this.actualPoint=recorded?recorded.p:-2
    this.actualSide=recorded?recorded.c:0
    this.actual=recorded?label(recorded.p,this.boardSize,this.opts.coordinateStyle,this.g.h):''
    this.branches=this.node.children.map((id:number)=>label(this.g.nodes[id].p,this.boardSize,this.opts.coordinateStyle,this.g.h))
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
    const grid=new GridLayout(this.g,this.board.width)
    const a=Math.round((x-grid.x)/grid.d),b=Math.round((y-grid.y)/grid.d)
    if(grid.contains(a,b)) this.play(b*this.boardSize+a)
  }
  preview(i:number):void {
    this.variation=i===this.variation?-1:i
    this.pv=this.variation<0?[]:this.choices[i].pv.slice(0,this.opts.previewLength)
    this.draw()
  }
  replace(g:Game,imported:boolean=false):void {
    const summary=g.sizeText()+' 路 · 共 '+(g.line().length-1)+' 手'
    clearTimeout(this.saveTimer)
    if(!this.save()) return
    let time=Date.now()
    while(fs.accessSync(this.ctx.filesDir+'/game-'+time+'.json')) time++
    this.currentFile='game-'+time+'.json'
    this.selectedGrade=-1
    this.gradePage=0
    this.g=g
    this.enter()
    this.save()
    if(imported) this.toast('棋谱已打开，'+summary)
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
        .fontColor(Color.White).backgroundColor(this.accent).border({width:0.8,color:$r('app.color.edge')}).attributeModifier(this.touchGlass).onClick(act)
    } else {
      Stack(){
        if(this.nativeGlass && deviceInfo.sdkApiVersion>=26){
          Row(){ Text(name).fontColor($r('app.color.ink')).fontSize(13).fontWeight(FontWeight.Medium) }
            .height(36).borderRadius(18).padding({left:10,right:10})
            .systemMaterial(new uiMaterial.ImmersiveMaterial({style:uiMaterial.ImmersiveStyle.THIN,interactive:true,applyShadow:false}))
        } else {
          Text(name).fontSize(13).fontColor($r('app.color.ink')).height(36).padding({left:10,right:10})
        }
      }.borderRadius(20).backgroundColor($r('app.color.card'))
        .border({width:0.8,color:$r('app.color.inset')}).shadow({radius:6,offsetY:2,color:'#142F2B18'}).onClick(act)
    }
  }
  @State opts:Options=new Options()
  private oldModel=0
  private oldVisits=128
  private oldKomi=7.5
  private oldReview=8

  gradeInk(k:number):Resource {
    const inks:Resource[]=[$r('app.color.grade0'),$r('app.color.grade1'),$r('app.color.grade2'),$r('app.color.grade3'),$r('app.color.grade4')]
    return inks[k]
  }
  tintInk():ResourceColor {
    if(this.opts.custom){
      return this.darkHM ? swatch(this.opts.hue,Math.min(45,this.opts.saturation),Math.max(88,this.opts.brightness)):this.accent
    }
    const ink:Resource[]=[$r('app.color.accent0'),$r('app.color.accent1'),$r('app.color.accent2'),$r('app.color.accent3'),$r('app.color.accent4')]
    return ink[this.opts.tint]
  }
  applyMode(mode:number):void {
    this.opts.appearance=mode
    const modes:ConfigurationConstant.ColorMode[]=[ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET,ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT,ConfigurationConstant.ColorMode.COLOR_MODE_DARK]
    this.ctx.getApplicationContext().setColorMode(modes[mode])
  }
  loadOptions():void {
    try {
      const path=this.ctx.filesDir+'/options.json'
      if(!fs.accessSync(path)) return
      const obj=JSON.parse(fs.readTextSync(path)) as Options
      if(obj.coordinateStyle!==1 && obj.coordinateStyle!==2) obj.coordinateStyle=0
      if(obj.sound===undefined) obj.sound=true
      if(!palette[obj.tint]) obj.tint=0
      obj.showActual=true
      obj.lastMove=true
      if(obj.hue===undefined){obj.custom=false;obj.hue=348;obj.saturation=65;obj.brightness=65}
      this.accent=obj.custom?buttonColor(obj.hue,obj.saturation,obj.brightness):palette[obj.tint]
      this.opts=obj
      this.applyMode(obj.appearance===1||obj.appearance===2?obj.appearance:0)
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
  @State advanced:boolean=false
  private colors=new CanvasRenderingContext2D(new RenderingContextSettings(true))
  drawColors():void {
    const c=this.colors
    if(c.width<=0 || c.height<=0) return
    for(let a=0;a<90;a++){
      for(let b=0;b<20;b++){
        c.fillStyle=swatch(a*4,100-b*5,this.opts.brightness)
        c.fillRect(a*c.width/90,b*c.height/20,c.width/90+1,c.height/20+1)
      }
    }
    if(this.opts.custom){
      c.beginPath()
      c.arc(this.opts.hue*c.width/360,(1-this.opts.saturation/100)*c.height,7,0,Math.PI*2)
      c.lineWidth=3
      c.strokeStyle='#222222'
      c.stroke()
      c.lineWidth=2
      c.strokeStyle='#FFFFFF'
      c.stroke()
    }
  }
  selectedColor():string {
    return this.opts.custom?swatch(this.opts.hue,this.opts.saturation,this.opts.brightness):this.accent
  }
  customColor():void {
    this.opts.custom=true
    this.accent=buttonColor(this.opts.hue,this.opts.saturation,this.opts.brightness)
    this.drawColors()
  }
  preset():number {
    if(this.model===0 && this.visits===32 && this.opts.reviewVisits===8) return 0
    if(this.model===0 && this.visits===128 && this.opts.reviewVisits===16) return 1
    if(this.model===1 && this.visits===512 && this.opts.reviewVisits===64) return 2
    return -1
  }
  @State section:number=0
  openSettings():void {
    this.section=0
    this.advanced=false
    this.oldModel=this.model
    this.oldVisits=this.visits
    this.oldKomi=this.komi
    this.oldReview=this.opts.reviewVisits
    this.heroReady=false
    this.ready=false
    this.chartReady=false
    this.settings=true
  }
  finishSettings():void {
    this.settings=false
    this.actual=this.actualPoint===-2?'':label(this.actualPoint,this.boardSize,this.opts.coordinateStyle,this.g.h)
    this.branches=this.node.children.map((id:number)=>label(this.g.nodes[id].p,this.boardSize,this.opts.coordinateStyle,this.g.h))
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
    } else if(this.oldVisits!==this.visits){
      this.start()
    }
    this.scheduleSave()
  }
  @Builder
  settingsLink(title:string,detail:string,page:number){
    Row({space:10}){
      Text(title).fontSize(16).fontColor($r('app.color.ink')).fontWeight(FontWeight.Medium)
      Blank()
      Text(detail).fontSize(13).fontColor($r('app.color.muted')).maxLines(1)
      Text('›').fontSize(22).fontColor(this.tintInk())
    }.width('100%').height(54).onClick(()=>{if(page===4){this.about=true}else{this.section=page}})
  }
  @Builder
  heading(name:string){
    Text(name).fontColor(this.tintInk()).fontSize(16).fontWeight(FontWeight.Bold).width('100%').margin({bottom:4})
  }
  @Builder
  controls(){
    Column(){
      Row(){
        if(this.section!==0){
          this.chip('‹ 返回',false,()=>{this.section=0})
          Blank()
        }
        Text(['设置','外观','声音','分析'][this.section]).fontColor(this.tintInk()).fontSize(25).fontWeight(FontWeight.Bold)
        Blank()
        Blank().width(8)
        this.chip('完成',true,()=>this.finishSettings())
      }.width('100%').height(68).padding({left:21,right:18}).attributeModifier(this.glass)
      Scroll(){
        Column({space:14}){
          if(this.section===0){
          Column(){
            this.settingsLink('外观',(this.opts.custom?'自选':tones[this.opts.tint])+' · '+skins[this.theme].name,1)
            Divider().color($r('app.color.inset'))
            this.settingsLink('分析',['最低','普通','深度'][this.preset()]??'自定义',3)
            Divider().color($r('app.color.inset'))
            this.settingsLink('声音',this.opts.sound?'已开启':'已关闭',2)
            Divider().color($r('app.color.inset'))
            this.settingsLink('关于','HMGO 1.1',4)
          }.padding({left:17,right:17,top:4,bottom:4}).backgroundColor($r('app.color.card')).borderRadius(24).attributeModifier(this.glass)
          } else if(this.section===1){
          Column({space:12}){
            this.heading('外观')
            ChoiceRow({accent:this.accent,title:'显示模式',values:[0,1,2],labels:['跟随系统','亮色','暗色'],selected:this.opts.appearance,choose:(v:number)=>{this.applyMode(v)}})
            ChoiceRow({accent:this.accent,title:'主题色',values:[0,1,2,3,4],labels:tones,selected:this.opts.custom?-1:this.opts.tint,choose:(v:number)=>{this.opts.tint=v;this.opts.custom=false;this.accent=palette[v];this.drawColors()}})
            Row(){
              Text('自选颜色').fontColor($r('app.color.ink'))
              Blank()
              Circle().width(18).height(18).fill(this.selectedColor())
              Text(this.selectedColor()).margin({left:8}).fontColor($r('app.color.muted')).fontSize(13)
            }.width('100%')
            Canvas(this.colors).width('100%').height(126).borderRadius(14).clip(true)
              .onReady(()=>this.drawColors()).onSizeChange(()=>this.drawColors())
              .onTouch((e:TouchEvent)=>{
                if(!e.touches.length || e.type===TouchType.Up) return
                this.opts.hue=Math.min(359,Math.max(0,Math.round(360*e.touches[0].x/this.colors.width)))
                this.opts.saturation=Math.min(100,Math.max(0,Math.round(100-100*e.touches[0].y/this.colors.height)))
                this.customColor()
                e.stopPropagation()
              })
            Row(){
              Text('明度').fontSize(14).fontColor($r('app.color.ink'))
              Slider({min:20,max:100,value:this.opts.brightness}).layoutWeight(1).selectedColor(this.accent)
                .onChange((v:number)=>{this.opts.brightness=v;this.customColor()})
            }.width('100%')
            PreferenceSwitch({title:'棋盘坐标',enabledValue:this.opts.coordinates,tint:this.tintInk(),updateValue:(v:boolean)=>{this.opts.coordinates=v;this.storeOptions()}})
            if(this.opts.coordinates){
              ChoiceRow({accent:this.accent,title:'坐标格式',values:[0,1,2],labels:['字母＋数字','数字＋数字','汉字＋数字'],selected:this.opts.coordinateStyle,choose:(v:number)=>{this.opts.coordinateStyle=v;this.storeOptions()}})
            }

            Row(){
              Text('棋具').fontColor(this.tintInk()).fontSize(16).fontWeight(FontWeight.Bold)
              Blank()
              Text(skins[this.theme].name).fontSize(13).fontColor($r('app.color.muted'))
            }.width('100%')
            this.skinStrip()
          }.padding(17).backgroundColor($r('app.color.card')).borderRadius(26).attributeModifier(this.glass)
          } else if(this.section===2){
          Column({space:12}){
            this.heading('声音')
            PreferenceSwitch({title:'落子声音',enabledValue:this.opts.sound,tint:this.tintInk(),updateValue:(v:boolean)=>{this.opts.sound=v;this.storeOptions();if(v)this.sound.play(false)}})
          }.padding(17).backgroundColor($r('app.color.card')).borderRadius(26).attributeModifier(this.glass)
          } else if(this.section===3){
          Column({space:12}){
            this.heading('分析强度')
            ChoiceRow({accent:this.accent,title:'算力预设',values:[0,1,2],labels:['最低','普通','深度'],selected:this.preset(),choose:(v:number)=>{
              this.model=v===2?1:0
              this.visits=[32,128,512][v]
              this.opts.reviewVisits=[8,16,64][v]
            }})
            Text(['减少耗电，适合快速浏览。','兼顾速度与精度，适合日常复盘。','使用更大模型，耗时和耗电较高。'][this.preset()]??'正在使用自定义参数。').fontColor($r('app.color.muted')).fontSize(13).width('100%')
            Text('更换模型会清除当前棋谱的旧评估。').fontColor($r('app.color.muted')).fontSize(12).width('100%')
          }.padding(17).backgroundColor($r('app.color.card')).borderRadius(26).attributeModifier(this.glass)
          Column({space:12}){
            this.heading('候选点')
            ChoiceRow({accent:this.accent,title:'最多显示',values:[1,3,5,8],selected:this.opts.count,choose:(v:number)=>{this.opts.count=v}})
            ChoiceRow({accent:this.accent,title:'胜率视角',values:[0,1],labels:['黑方','行棋方'],selected:this.opts.perspective,choose:(v:number)=>{this.opts.perspective=v}})
            ChoiceRow({accent:this.accent,title:'变化手数',values:[4,8,12,16],selected:this.opts.previewLength,choose:(v:number)=>{this.opts.previewLength=v}})
          }.padding(17).backgroundColor($r('app.color.card')).borderRadius(26).attributeModifier(this.glass)
          if(this.advanced){
            this.chip('收起专业参数  −',false,()=>{this.advanced=false})
          } else {
            this.chip('专业参数  ＋',false,()=>{this.advanced=true})
          }
          if(this.advanced){
          Column({space:12}){
            this.heading('专业参数')
            ChoiceRow({accent:this.accent,title:'模型',values:[0,1],labels:['快速 B6','深入 B10'],selected:this.model,choose:(v:number)=>{this.model=v}})
            ChoiceRow({accent:this.accent,title:'单局面访问量',values:[32,128,512,2048],selected:this.visits,choose:(v:number)=>{this.visits=v}})
            ChoiceRow({accent:this.accent,title:'全盘每手访问量',values:[8,16,32,64],selected:this.opts.reviewVisits,choose:(v:number)=>{this.opts.reviewVisits=v}})
            ChoiceRow({accent:this.accent,title:'问题手阈值',values:[3,5,10,15],selected:this.opts.lossThreshold,choose:(v:number)=>{this.opts.lossThreshold=v}})
            Text('当行棋方胜率下降达到所选百分点时，曲线标红并列入问题手。').fontSize(12).fontColor($r('app.color.muted')).width('100%')
            if(!this.home){
              Row({space:12}){
                Text('当前棋谱贴目').fontColor($r('app.color.ink')).fontSize(15)
                Blank()
                this.chip('−',false,()=>{this.komi=Math.max(-100,this.komi-0.5)})
                Text(String(this.komi)).fontColor($r('app.color.ink'))
                this.chip('＋',false,()=>{this.komi=Math.min(100,this.komi+0.5)})
              }.width('100%')
            }
            Text('更换模型或调整贴目会清除当前棋谱的旧评估。').fontSize(12).fontColor($r('app.color.muted')).width('100%')
          }.padding(17).backgroundColor($r('app.color.card')).borderRadius(26).attributeModifier(this.glass)
          }
          }
        }.width('100%').constraintSize({maxWidth:640}).padding({left:14,right:14,bottom:32})
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').height('100%').backgroundColor($r('app.color.background'))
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
        Image(icon).width(20).height(20).fillColor(this.pressed===id?'#FFFFFF':this.tintInk())
        Text(name).fontSize(12).fontColor(this.pressed===id?'#FFFFFF':$r('app.color.ink')).fontWeight(FontWeight.Medium)
      }.justifyContent(FlexAlign.Center).width('100%').height('100%')
    }.height(50).layoutWeight(1).borderRadius(14).padding(0)
      .backgroundColor(this.pressed===id?this.accent:Color.Transparent)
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
      Divider().vertical(true).height(26).color($r('app.color.inset'))
      this.navKey(4,'停着',$r('app.media.nav_pass'),()=>this.play(-1))
    }.width('100%').padding(5).backgroundColor($r('app.color.card')).borderRadius(25).attributeModifier(this.touchGlass)
      .shadow({radius:7,offsetY:2,color:'#102B362A'})
  }
  modeOn(id:number):boolean {
    return id===0 ? this.live : id===1 ? this.area : this.numbers
  }
  @Builder
  modeSwitch(name:string,id:number,fn:(v:boolean)=>void){
    Row({space:4}){
      Text(name).fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.modeOn(id)?this.tintInk():$r('app.color.muted'))
      Toggle({type:ToggleType.Switch,isOn:this.modeOn(id)}).selectedColor(this.tintInk()).switchPointColor(Color.White)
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
    }.width('100%').padding({left:12,right:12,top:5,bottom:5}).backgroundColor($r('app.color.card'))
      .borderRadius(23).attributeModifier(this.glass).justifyContent(FlexAlign.SpaceBetween)
  }
  @Builder
  sideButton(side:number,name:string){
    Button(name,{type:ButtonType.Normal}).fontSize(13).height(32).layoutWeight(1)
      .fontColor(this.selectedSide===side?Color.White:$r('app.color.muted'))
      .backgroundColor(this.selectedSide===side?this.accent:Color.Transparent).borderRadius(13)
      .onClick(()=>{this.selectedSide=side;this.gradePage=0})
  }
  @Builder
  gradeLine(k:number){
    Button({type:ButtonType.Normal}){
      Row({space:8}){
        Text(grades[k]).fontColor(this.gradeInk(k)).fontSize(14).fontWeight(FontWeight.Medium).width(62)
        Progress({value:this.report.share(this.selectedSide,k),total:100,type:ProgressType.Linear})
          .color(this.gradeInk(k)).backgroundColor($r('app.color.inset')).style({strokeWidth:7}).layoutWeight(1)
        Text(this.report.counts[this.selectedSide][k]+' 手').fontSize(12).fontColor($r('app.color.muted')).width(47).textAlign(TextAlign.End)
        Text(this.report.totals[this.selectedSide] ? this.report.share(this.selectedSide,k).toFixed(1)+'%':'—')
          .width(52).textAlign(TextAlign.End).fontColor($r('app.color.ink')).fontSize(13).fontWeight(FontWeight.Medium)
        Text(this.selectedGrade===k?'−':'＋').width(14).fontSize(13).fontColor($r('app.color.muted'))
      }.width('100%')
    }.backgroundColor(this.selectedGrade===k?$r('app.color.inset'):Color.Transparent).padding({left:5,right:5})
      .width('100%').height(39).borderRadius(9)
      .onClick(()=>{this.gradePage=0;this.selectedGrade=this.selectedGrade===k?-1:k})
  }
  @Builder
  moveList(k:number){
    Column({space:3}){
      if(!this.report.counts[this.selectedSide][k]){
        Text('已评着手中暂无此类').fontSize(13).fontColor($r('app.color.muted')).margin(10)
      }
      ForEach(this.report.select(this.selectedSide,k).slice(this.gradePage*8,this.gradePage*8+8),(m:RatedMove)=>{
        Button({type:ButtonType.Normal}){
          Row(){
            Text('第 '+m.depth+' 手').width(78).fontColor($r('app.color.ink')).fontSize(14)
            Text((m.color===1?'黑 ':'白 ')+this.coord(m.name)).fontSize(14).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
            Blank()
            Text('胜率 '+(m.loss>0?'−':m.loss<0?'+':'')+Math.abs(m.loss).toFixed(1)+'%  ›')
              .fontColor(m.loss>0?this.gradeInk(4):this.tintInk()).fontSize(13)
          }.width('100%')
        }.width('100%').height(38).borderRadius(9).padding({left:10,right:10})
          .backgroundColor(this.node.depth===m.depth?$r('app.color.inset'):$r('app.color.inset')).onClick(()=>this.locate(m.depth))
      },(m:RatedMove)=>m.depth+'-'+m.color+'-'+m.name+'-'+m.loss)
      if(this.report.counts[this.selectedSide][k]>8){
        Row(){
          Button('上页').fontSize(12).fontColor(this.tintInk()).backgroundColor($r('app.color.inset')).height(30)
            .enabled(this.gradePage>0).onClick(()=>{this.gradePage--})
          Blank()
          Text((this.gradePage+1)+' / '+Math.ceil(this.report.counts[this.selectedSide][k]/8)).fontSize(12).fontColor($r('app.color.muted'))
          Blank()
          Button('下页').fontSize(12).fontColor(this.tintInk()).backgroundColor($r('app.color.inset')).height(30)
            .enabled((this.gradePage+1)*8<this.report.counts[this.selectedSide][k]).onClick(()=>{this.gradePage++})
        }.width('100%').margin({top:6})
      }
    }.width('100%').padding({top:3,bottom:6})
  }
  @Builder
  reviewPanel(){
    Column({space:8}){
      Row(){
        Text('着手评价').fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        Blank()
        Button(this.batch?'停止分析':'全盘分析').height(35).fontSize(14)
          .backgroundColor(this.batch?'#A44837':this.accent).onClick(()=>this.review())
      }.width('100%')
      Row(){
        this.sideButton(0,'全部')
        this.sideButton(1,'黑棋')
        this.sideButton(2,'白棋')
      }.padding(3).width('100%').borderRadius(15).backgroundColor($r('app.color.inset'))
      Row(){
        Text('已评 '+this.report.totals[this.selectedSide]+' 手').fontSize(13).fontColor($r('app.color.muted'))
        Blank()
        Text(this.batch?this.status:'全盘待评 '+this.report.pending+' 手').fontSize(12).fontColor(this.tintInk())
      }.width('100%')
      Column(){
        ForEach([0,1,2,3,4],(k:number)=>{
          this.gradeLine(k)
          if(this.selectedGrade===k){ this.moveList(k) }
        })
      }.width('100%')
      Divider().color($r('app.color.inset'))
      Row(){
        Text('点类别展开，再点手数回到棋盘').fontSize(12).fontColor($r('app.color.muted'))
        Blank()
        Text(this.explain?'收起':'评价规则').fontColor(this.tintInk()).fontSize(13).padding(5).onClick(()=>{this.explain=!this.explain})
      }.width('100%')
      if(this.explain){
        Text('按行棋方落子前后的胜率和目差估算。胜率损失 ≥12 个百分点或损失 ≥5 目为臭棋，≥5 个百分点或 ≥2 目为俗手。两项损失均不超过 1.5 个百分点和 0.75 目为好手，其中命中首选且领先次选至少 5 个百分点为神之一手。其余为普通手。前后局面均需至少 8 次访问，停着不计。低访问量时评价容易变化。')
          .fontSize(13).lineHeight(21).fontColor($r('app.color.muted')).width('100%')
      }
    }.width('100%').padding(14).backgroundColor($r('app.color.card')).borderRadius(18)
  }

  @Builder
  boardPanel() {
    Column({space:9}){
      Row(){
        Text(this.title).fontColor($r('app.color.ink')).fontSize(15).fontWeight(FontWeight.Bold).layoutWeight(1)
          .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
        Text(this.g.sizeText()+' 路  ·  贴 '+this.komi+' 目').fontSize(12).fontColor($r('app.color.muted'))
      }.width('100%')
      if(!this.pv.length){
        Row({space:4}){
          Text(this.opts.perspective===1 && this.node.turn===2?'白方胜率':'黑方胜率').fontColor($r('app.color.ink')).fontSize(12)
          Blank()
        }.width('100%')
      }
      if(this.g.view.length){
        if(this.localView){
          this.chip('查看全盘',false,()=>{this.localView=false;this.g.cropped=false;this.draw()})
        } else {
          this.chip('查看局部',false,()=>{this.localView=true;this.g.cropped=true;this.draw()})
        }
      }
      Canvas(this.board).width('100%').aspectRatio(1).borderRadius(12).clip(true)
        .onReady(()=>{this.ready=true;this.draw()}).onSizeChange(()=>this.draw())
        .onClick((e:ClickEvent)=>this.tap(e.x,e.y))
      Row(){
        Text((this.node.turn===1?'● 黑':'○ 白')+'棋行棋').fontSize(14).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        if(this.report.current>=0){
          Text(grades[this.report.current]).fontSize(13).fontWeight(FontWeight.Bold)
            .fontColor(this.gradeInk(this.report.current)).backgroundColor($r('app.color.card')).borderRadius(10)
            .padding({left:9,right:9,top:3,bottom:3})
        } else {
          Text(this.node.depth>0 && this.node.p>=0?'待评价':'黑提 '+this.node.caps[1]+'   白提 '+this.node.caps[2]).fontColor($r('app.color.muted')).fontSize(13)
        }
        Text('第 '+this.node.depth+' / '+this.total+' 手').fontSize(14).fontColor($r('app.color.ink'))
      }.width('100%').justifyContent(FlexAlign.SpaceBetween)
      if(this.opts.showActual && this.actual && !this.pv.length){
        Row({space:9}){
          Circle().width(14).height(14).fill(this.actualSide===1?'#201C25':Color.White).stroke('#CD6636').strokeWidth(2)
          Text('实战下一手').fontSize(13).fontColor($r('app.color.muted'))
          Text((this.actualSide===1?'黑 ':'白 ')+this.actual).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink')).fontSize(15)
          Blank()
          Text('走到第 '+(this.node.depth+1)+' 手  ›').fontSize(13).fontColor(this.tintInk())
        }.width('100%').padding(12).borderRadius(20).backgroundColor($r('app.color.card')).attributeModifier(this.touchGlass)
          .onClick(()=>{this.node.chosen=0;this.jump(this.node.depth+1)})
      }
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
          Text('变化  '+this.pv.map((v:string)=>this.coord(v)).join('  ')).layoutWeight(1).fontSize(13).fontColor($r('app.color.ink'))
          this.chip('试下首手',false,()=>this.play(point(this.pv[0],this.boardSize,this.g.h)))
          this.chip('退出',true,()=>this.preview(-1))
        }.width('100%')
      }
    }.width('100%').margin({bottom:14})
  }
  coord(v:string):string {
    return v==='停着'?v:label(point(v,this.boardSize,this.g.h),this.boardSize,this.opts.coordinateStyle,this.g.h)
  }
  actualSummary():string {
    const m=this.data?.moveInfos.find((a:Choice)=>point(a.move,this.boardSize,this.g.h)===this.actualPoint)
    return '实战  '+this.actual+(m?'    '+pct(candidateRate(m.winrate,this.node.turn,this.opts.perspective))+'    '+lead(m.scoreLead):'    暂无候选估值')
  }
  @Builder
  analysisPanel() {
    Column({space:12}){
      this.modes()
      Column({space:10}){
        Row(){
          Text('黑胜率').fontColor($r('app.color.muted')).fontSize(13)
          Blank()
          Text(this.status).fontSize(12).fontColor(this.tintInk())
        }.width('100%')
        Row(){
          Text(this.stat?pct(this.stat.winrate):'—').fontSize(30).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Blank()
          Text(this.stat?lead(this.stat.scoreLead):'等待评估').fontSize(16).fontColor($r('app.color.ink'))
          Text('  /  '+(this.stat?.visits??0)+' 访问').fontSize(12).fontColor($r('app.color.muted'))
        }.width('100%')
        Progress({value:(this.stat?.winrate??0.5)*100,total:100,type:ProgressType.Linear})
          .style({strokeWidth:8}).color($r('app.color.ink')).backgroundColor($r('app.color.inset')).width('100%')
        if(this.choices.length){
          if(this.opts.showActual && this.actual){
            Text(this.actualSummary()).fontSize(14).fontColor(this.tintInk()).width('100%').fontWeight(FontWeight.Medium)
          }
          Row(){
            Text('候选点').layoutWeight(1).fontColor($r('app.color.ink')).fontSize(14)
            Text(this.opts.perspective===1 && this.node.turn===2?'白胜率':'黑胜率').width('24%').fontColor($r('app.color.ink')).fontSize(13)
            Text('目差').width('30%').fontColor($r('app.color.ink')).fontSize(13)
            Text('访问').width('16%').fontColor($r('app.color.ink')).fontSize(13).textAlign(TextAlign.End)
          }.width('100%')
          ForEach(this.choices,(m:Choice,i:number)=>{
            Row(){
              Text(String(i+1)).fontSize(12).fontColor(lettering(i,this.choices.length)).textShadow({radius:2,color:'#10152B'}).backgroundColor(marker(i,this.choices.length))
                .width(21).height(21).borderRadius(11).textAlign(TextAlign.Center)
              Text(' '+label(point(m.move,this.boardSize,this.g.h),this.boardSize,this.opts.coordinateStyle,this.g.h)).layoutWeight(1).fontColor($r('app.color.ink')).fontSize(14).fontWeight(FontWeight.Bold)
              Text(pct(candidateRate(m.winrate,this.node.turn,this.opts.perspective))).width('24%').fontColor($r('app.color.ink')).fontSize(13)
              Text(lead(m.scoreLead)).width('30%').fontColor($r('app.color.ink')).fontSize(13)
              Text(String(m.visits)).width('16%').fontColor($r('app.color.ink')).fontSize(13).textAlign(TextAlign.End)
            }.height(34).width('100%').borderRadius(6)
              .backgroundColor(this.variation===i?$r('app.color.inset'):Color.Transparent)
              .onClick(()=>this.preview(i))
          },(m:Choice,i:number)=>i+'-'+this.opts.perspective+'-'+this.choices.length+JSON.stringify(m))
          Text('点击候选行预览变化。').fontSize(12).fontColor($r('app.color.muted')).width('100%')
        }
        if(this.area){
          Text('方块越大，归属越明确。黑白分别表示双方预计控制的区域。').fontSize(12).fontColor($r('app.color.muted'))
        }
      }.padding(18).backgroundColor($r('app.color.card')).borderRadius(25).attributeModifier(this.glass)
      this.reviewPanel()
      Column({space:10}){
        Row(){
          Text('胜率走势').fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Blank()
          Text('黑方  ·  点击跳转').fontSize(12).fontColor($r('app.color.muted'))
        }.width('100%')
        Canvas(this.graph).height(90).width('100%')
          .onReady(()=>{this.chartReady=true;this.updateGraph()}).onSizeChange(()=>this.updateGraph())
          .onClick((e:ClickEvent)=>this.locate(Math.round(this.total*(e.x-3)/(this.graph.width-6))))
        Slider({value:this.node.depth,min:0,max:Math.max(1,this.total),step:1})
          .selectedColor(this.tintInk()).blockColor($r('app.color.ink')).enabled(this.total>0)
          .onChange((v:number,mode:SliderChangeMode)=>{
            if(mode===SliderChangeMode.End || mode===SliderChangeMode.Click) this.jump(v)
          })
        if(this.drops.length){
          Text('问题手  ·  胜率损失').fontColor($r('app.color.ink')).fontWeight(FontWeight.Bold).width('100%')
          ForEach(this.drops,(d:Drop)=>{
            Row(){
              Text('第 '+d.depth+' 手   '+d.color+' '+d.name).fontSize(14).fontColor($r('app.color.ink'))
              Blank()
              Text('−'+(d.loss*100).toFixed(1)+' 个百分点  ›').fontColor(this.gradeInk(4)).fontSize(14)
            }.height(32).width('100%').onClick(()=>this.locate(d.depth))
          },(d:Drop)=>JSON.stringify(d))
        } else {
          Text('全盘分析后，这里会列出胜率下降至少 '+this.opts.lossThreshold+' 个百分点的着手。').fontColor($r('app.color.muted')).fontSize(12)
        }
      }.padding(18).backgroundColor($r('app.color.card')).borderRadius(25).attributeModifier(this.glass)
      TextArea({text:this.draft,placeholder:'为当前局面添加注释…'}).backgroundColor($r('app.color.card'))
        .fontSize(14).fontColor($r('app.color.ink')).height(95).onChange((v:string)=>{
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
      }.width('100%').height(58).padding({left:16,right:16}).attributeModifier(this.glass)
      Scroll(this.pageScroll){
        Column(){

          GridRow({columns:12,gutter:{x:18,y:0},breakpoints:{value:['680vp'],reference:BreakpointsReference.ComponentSize}}){
            GridCol({span:{xs:12,sm:7,md:7,lg:7,xl:7,xxl:7}}){this.boardPanel()}
            GridCol({span:{xs:12,sm:5,md:5,lg:5,xl:5,xxl:5}}){this.analysisPanel()}
          }
        }.width('100%').constraintSize({maxWidth:1300}).padding({left:12,right:12,bottom:28})
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').height('100%').backgroundColor($r('app.color.background'))
      
      
  }

  @Builder
  actionLabel(opening:boolean){
    if(opening){
      Image($r('app.media.folder')).fillColor($r('app.color.ink')).width(22).height(22)
    } else {
      Text('＋').fontSize(24).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
    }
    Text(opening?'打开棋谱':'新建棋谱').fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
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
      .backgroundColor($r('app.color.card'))
      .border({width:1,color:$r('app.color.inset')}).shadow({radius:12,offsetY:4,color:'#4020170B'})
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
              .outline({width:this.theme===i?2:0,color:this.tintInk(),radius:16}).margin(3)
            Text(s.name).fontSize(13).fontColor(this.theme===i?this.tintInk():$r('app.color.muted'))
              .fontWeight(this.theme===i?FontWeight.Bold:FontWeight.Regular)
          }.onClick(()=>this.chooseSkin(i))
        },(s:Skin)=>s.key)
      }.padding({top:3,bottom:10})
    }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
  }
  @Builder
  historyActions(row:SavedGame){
    Row({space:6}){
      Button(row.pinned?'取消置顶':'置顶').height(48).fontSize(14).backgroundColor(this.accent).onClick(()=>this.togglePin(row))
      Button('删除').height(48).fontSize(14).backgroundColor('#BC3944').onClick(()=>this.deleteRecord(row))
    }.padding({left:8})
  }
  @Builder
  landing(){
    List({space:10,scroller:this.recordList}){
      ListItem(){
      Column(){
        Row({space:8}){
          Column({space:1}){
            Text('HMGO').fontSize(25).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
            Text('围棋复盘').fontSize(12).letterSpacing(2).fontColor(this.tintInk())
          }.alignItems(HorizontalAlign.Start)
          Blank()
          this.chip('设置',false,()=>this.openSettings())
        }.width('100%').height(92)
        Canvas(this.hero).width('100%').aspectRatio(this.wide?2.45:1.48).onSizeChange(()=>{if(this.heroReady && this.texture) cover(this.hero,this.texture)}).borderRadius(28).clip(true)
          .backgroundColor('#D2B686').onReady(()=>{
            this.heroReady=true
            if(this.texture) cover(this.hero,this.texture)
          })
        Row({space:12}){
          this.homeButton(true)
          this.homeButton(false)
        }.width('100%').margin({top:16})
        Button('拍照数子').width('100%').height(48).fontSize(16).fontWeight(FontWeight.Medium)
          .backgroundColor($r('app.color.card')).fontColor($r('app.color.ink')).attributeModifier(this.touchGlass)
          .margin({top:12}).onClick(()=>{this.heroReady=false;this.scanning=true})
        if(!this.records.length){
          Row({space:10}){
            ForEach([9,13,19],(n:number)=>{
              Button(n+' 路').layoutWeight(1).height(48).backgroundColor($r('app.color.card')).fontColor(this.tintInk()).fontSize(16).attributeModifier(this.touchGlass)
                .onClick(()=>{this.homeAction(false);this.newSize=n})
            })
          }.width('100%').margin({top:22})
        }
        if(this.records.length){
          Row(){
            Text('继续复盘').fontSize(20).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
            Blank()
            Text(this.records.length+' 盘').fontSize(13).fontColor($r('app.color.muted'))
          }.width('100%').padding({left:4,right:4,top:26,bottom:4})
        }
      }.width('100%')
      }
      ForEach(this.records,(row:SavedGame)=>{
        ListItem(){
          Row({space:12}){
            Column({space:7}){
              Row({space:6}){
                if(row.pinned){Text('置顶').fontSize(12).fontColor(this.tintInk())}
                Text(row.name).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink')).maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis}).layoutWeight(1)
              }.width('100%')
              Text(row.detail+'   ·   '+this.dateLabel(row.updated)).fontColor($r('app.color.muted')).fontSize(12).maxLines(1)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Text('›').fontSize(26).fontColor(this.tintInk())
          }.width('100%').padding(17).borderRadius(21).backgroundColor($r('app.color.card')).onClick(()=>this.resumeRecord(row))
        }.swipeAction({end:{builder:()=>{this.historyActions(row)}}})
      },(row:SavedGame)=>row.file+':'+row.updated+':'+row.pinned)
    }.width('100%').constraintSize({maxWidth:680}).height('100%').padding({left:18,right:18,bottom:12}).scrollBar(BarState.Off)
  }
  dateLabel(time:number):string {
    const d=new Date(time)
    return (d.getMonth()+1)+'/'+d.getDate()+' '+('0'+d.getHours()).slice(-2)+':'+('0'+d.getMinutes()).slice(-2)
  }
  @Builder
  createPage(){
    Scroll(){
      Column({space:20}){
        Row(){
          this.chip('取消',false,()=>{this.creating=false})
          Blank()
          Text('新建棋谱').fontColor($r('app.color.ink')).fontSize(21).fontWeight(FontWeight.Bold)
          Blank()
          this.chip('创建',true,()=>this.newGame())
        }.width('100%').height(72)
        Column({space:16}){
          ForEach([1,2],(c:number)=>{
            Row({space:12}){
              Image($rawfile(skins[this.theme].file(c===1?'black':'white'))).width(30).height(30)
                .shadow({color:'#45231D10',offsetY:2,radius:4})
              TextInput({text:c===1?this.newBlack:this.newWhite,placeholder:c===1?'黑方姓名':'白方姓名'})
                .backgroundColor(Color.Transparent).fontSize(16).fontColor($r('app.color.ink')).layoutWeight(1).maxLength(32)
                .onChange((v:string)=>{if(c===1)this.newBlack=v;else this.newWhite=v})
            }.width('100%')
            if(c===1){ Divider().color('#20282220') }
          })
        }.padding(18).backgroundColor($r('app.color.card')).borderRadius(24)
        ChoiceRow({accent:this.accent,title:'棋盘',values:[9,13,19],labels:['9 路','13 路','19 路'],selected:this.newSize,choose:(v:number)=>{this.newSize=v}})
        Row({space:12}){
          Text('贴目').fontSize(16).fontColor($r('app.color.ink'))
          Blank()
          this.chip('−',false,()=>{this.newKomi=Math.max(-100,this.newKomi-0.5)})
          Text(String(this.newKomi)).fontColor($r('app.color.ink')).width(52).textAlign(TextAlign.Center)
          this.chip('＋',false,()=>{this.newKomi=Math.min(100,this.newKomi+0.5)})
        }.width('100%')
        Text('中国规则，黑先。').fontSize(13).fontColor($r('app.color.muted')).width('100%')
      }.width('100%').constraintSize({maxWidth:600}).padding({left:20,right:20})
    }.width('100%').height('100%').align(Alignment.Top)
  }
  @Builder
  privacySection(heading:string,body:string){
    Column({space:7}){
      Text(heading).fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.tintInk())
      Text(body).fontSize(15).lineHeight(24).fontColor($r('app.color.ink'))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
  @Builder
  privacyPrompt(){
    Stack(){
      Column().width('100%').height('100%').backgroundColor($r('app.color.background'))
      Scroll(){
        Column({space:18}){
          Image($r('app.media.app_icon')).width(58).height(58).borderRadius(15)
          Text('欢迎使用 HMGO').fontSize(24).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Text('隐私政策提示').fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.tintInk())
          Text('请在使用前阅读隐私政策。无需登录。棋谱、主动拍摄或选择的照片与 AI 分析均在本机处理，不会上传。HMGO 不保存原图。导入的 SGF 可能包含棋手姓名与注释。')
            .fontSize(16).lineHeight(25).fontColor($r('app.color.ink'))
          Text('同意后会在本机保存对局与设置，便于下次继续。如不同意，应用将退出。')
            .fontSize(15).lineHeight(24).fontColor($r('app.color.ink'))
          Button('阅读《隐私政策》全文').fontColor(this.tintInk()).fontSize(16).backgroundColor($r('app.color.inset'))
            .width('100%').height(46).onClick(()=>{this.about=true})
          Button('同意并继续').fontSize(16).fontColor(Color.White).backgroundColor(this.accent)
            .width('100%').height(46).onClick(()=>this.acceptPrivacy())
          Button('不同意并退出').fontSize(16).fontColor($r('app.color.ink')).backgroundColor($r('app.color.inset'))
            .width('100%').height(46).onClick(()=>{this.ctx.terminateSelf().catch(()=>this.toast('请使用系统返回键退出'))})
        }.width('100%').constraintSize({maxWidth:440}).padding(24).backgroundColor($r('app.color.background')).borderRadius(28)
      }.width('100%').height('100%').padding({left:18,right:18,top:24,bottom:24})
    }.width('100%').height('100%')
  }
  @Builder
  aboutPage(){
    Scroll(){
      Column({space:21}){
        Row(){
          Text('关于 HMGO').fontColor($r('app.color.ink')).fontWeight(FontWeight.Bold).fontSize(25)
          Blank()
          this.chip('返回',false,()=>{this.about=false})
        }.width('100%').height(68)
        Row({space:14}){
          Image($r('app.media.app_icon')).width(62).height(62).borderRadius(15)
          Column({space:6}){
            Text('HMGO   1.1').fontWeight(FontWeight.Bold).fontColor($r('app.color.ink')).fontSize(20)
            Text('开发者　'+this.publisher).fontColor(this.tintInk()).fontSize(15)
          }.alignItems(HorizontalAlign.Start)
        }.width('100%')
        Text('围棋打谱与复盘工具。内置 KataGo，使用手机算力分析局面，胜率与着手评价仅供参考。').fontSize(15).lineHeight(24).fontColor($r('app.color.muted'))
        Divider().color('#24282220')
        Text('隐私政策').fontWeight(FontWeight.Bold).fontSize(22).fontColor($r('app.color.ink'))
        this.privacySection('棋谱读取与分析','无需注册或登录。仅在你选择文件后读取导入的 SGF，文件可能包含姓名和对局信息。棋谱与分析结果在本机处理，应用不联网、不上传这些数据。')
        this.privacySection('拍照数子','仅在你主动拍摄或选取照片时通过系统相机或相册获取所选图片，在本机内存中识别。HMGO 不上传或保存原图，进入复盘后保存棋子位置和行棋方。系统相机可能将照片保存到相册。')
        this.privacySection('保存、导出与删除','对局和偏好设置保存在应用本地。你可以在系统设置中清除应用数据。导出的棋谱由你选择保存位置，需在文件管理器中单独删除。')
        this.privacySection('处理范围与期限','本政策自 2026 年 12 月 17 日生效，适用于鸿蒙应用 HMGO。应用不接入广告或行为追踪服务，不需要通讯录、定位、相机或麦克风权限。每次新建或导入的棋谱会单独保存，可在首页左滑删除，偏好保留至修改、清除数据或卸载。清除前请先导出需要的棋谱。')
        this.privacySection('棋子识别模型','使用 KifuCam 的 nn_bew 模型（MIT），Copyright © 2018 Andreas Hauenstein。原许可随应用收录于 KifuCam-LICENSE.txt。')
        this.privacySection('未成年人','请与监护人一起阅读本政策。不满十四周岁请在监护人同意和指导下使用，建议用黑棋和白棋代替真实姓名。')
        this.privacySection('政策更新与反馈','处理方式改变时会更新本政策，并在需要时另行告知并征得同意。隐私问题可通过应用市场的开发者联系方式反馈。一般问题也可通过 GitHub 项目 huangkaile22-prog/HMGO 的 Issues 反馈，请勿公开私人信息或棋谱。')
        if(this.needsPrivacy){
          Button('返回隐私提示').width('100%').backgroundColor(this.accent).onClick(()=>{this.about=false})
        }
      }.alignItems(HorizontalAlign.Start).width('100%').constraintSize({maxWidth:600}).padding({left:22,right:22,bottom:38})
    }.width('100%').height('100%').backgroundColor($r('app.color.background')).align(Alignment.Top)
  }
  @StorageLink('insetTop') insetTop:number=0
  @StorageLink('insetBottom') insetBottom:number=0
  @StorageLink('insetLeft') insetLeft:number=0
  @StorageLink('insetRight') insetRight:number=0
  build(){
    Column(){
      if(this.about){ this.aboutPage() }
      else if(this.needsPrivacy){ this.privacyPrompt() }
      else if(this.settings){ this.controls() }
      else if(this.home){
        if(this.scanning){ Scan({accent:this.accent,close:()=>{this.scanning=false},review:(g:Game)=>{this.replace(g)}}) }
        else if(this.creating){ this.createPage() }
        else { this.landing() }
      } else { this.workspace() }
    }.width('100%').height('100%').backgroundColor($r('app.color.background'))
      .onSizeChange((_,size)=>{this.wide=Number(size.width)>=600 || Number(size.width)>Number(size.height)})
      .padding({top:this.insetTop+'px',bottom:this.insetBottom+'px',left:this.insetLeft+'px',right:this.insetRight+'px'})
  }
}
