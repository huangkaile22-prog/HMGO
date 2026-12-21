import { camera, cameraPicker } from '@kit.CameraKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { image } from '@kit.ImageKit'
import { fileIo as fs } from '@kit.CoreFileKit'
import { common } from '@kit.AbilityKit'
import { Game } from './Game'
import engine from 'libentry.so'

interface Spot { x:number; y:number }
interface ScanResult { size:number; cells:number[]; grid:Spot[] }

@Component
export struct Scan {
  @Prop accent:string
  close:()=>void=()=>{}
  review:(g:Game)=>void=()=>{}
  @State busy:boolean=false
  @State n:number=19
  @State ratio:number=1
  @State requested:number=0
  @State cells:number[]=[]
  @State turn:number=0
  @State errorText:string=''
  @State loaded:boolean=false
  private pixels?:image.PixelMap
  private data:ArrayBuffer=new ArrayBuffer(0)
  private photo_width=0
  private photo_height=0
  private grid:Spot[]=[]
  private canvas=new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private disposed=false

  aboutToDisappear():void {
    this.disposed=true
    this.pixels?.release()
  }
  async select(capture:boolean):Promise<void>{
    if(this.busy) return
    this.busy=true
    this.errorText=''
    try {
      let uri=''
      if(capture){
        const ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
        const res=await cameraPicker.pick(ctx,[cameraPicker.PickerMediaType.PHOTO],
          {cameraPosition:camera.CameraPosition.CAMERA_POSITION_BACK})
        if(res.resultCode!==0) return
        uri=res.resultUri
      } else {
        const picker=new photoAccessHelper.PhotoViewPicker()
        const res=await picker.select({MIMEType:photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,maxSelectNumber:1})
        uri=res.photoUris[0]
      }
      if(!uri || this.disposed) return
      const file=await fs.open(uri,fs.OpenMode.READ_ONLY)
      try {
        const src=image.createImageSource(file.fd)
        try {
          const info=await src.getImageInfo()
          const scale=Math.min(1,1600/Math.max(info.size.width,info.size.height))
          const map=await src.createPixelMap({desiredPixelFormat:image.PixelMapFormat.RGBA_8888,
            desiredSize:{width:Math.round(info.size.width*scale),height:Math.round(info.size.height*scale)}})
          const size=(await map.getImageInfo()).size
          const buffer=new ArrayBuffer(map.getPixelBytesNumber())
          await map.readPixelsToBuffer(buffer)
          if(this.disposed){map.release();return}
          this.pixels?.release()
          this.pixels=map
          this.data=buffer
          this.photo_width=size.width
          this.photo_height=size.height
          this.ratio=this.photo_width/this.photo_height
          this.loaded=true
          this.requested=0
        } finally { src.release() }
      } finally { fs.closeSync(file) }
      await this.recognize(0)
    } catch(e){this.errorText='未能打开照片，请重试或从相册选择。'}
    finally {this.busy=false}
  }
  async recognize(requested:number):Promise<void>{
    this.busy=true
    this.errorText=''
    this.requested=requested
    this.turn=0
    this.grid=[]
    this.cells=[]
    this.draw()
    try {
      const ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
      const model=await ctx.resourceManager.getRawFileContent('stone.bin')
      const raw=await engine.scan(this.data,this.photo_width,this.photo_height,requested,model.buffer)
      if(this.disposed) return
      const result=JSON.parse(raw) as ScanResult
      if(!result.size){
        this.errorText='没有找到完整网格。请尽量正对棋盘，拍全四角并避免反光，或指定路数重试。'
        return
      }
      this.n=result.size
      this.grid=result.grid
      this.cells=result.cells
      this.draw()
    } catch(e){this.errorText='识别未完成，请更换照片重试。'}
    finally {this.busy=false}
  }
  draw():void {
    const c=this.canvas
    if(!this.pixels || !c.width || !c.height) return
    c.clearRect(0,0,c.width,c.height)
    c.drawImage(this.pixels,0,0,c.width,c.height)
    const pts=this.grid
    for(let i=0;i<pts.length;i++){
      const pt=pts[i],x=pt.x*c.width/this.photo_width,y=pt.y*c.height/this.photo_height
      const stone=this.cells[i]
      c.beginPath()
      c.arc(x,y,stone?Math.max(3,c.width/this.n*0.2):1.5,0,Math.PI*2)
      c.fillStyle=stone===1?'#101018':stone===2?'#FFFFFF':'#42CEFF'
      c.fill()
      c.strokeStyle=stone===1?'#FFFFFF':'#182843'
      c.lineWidth=1
      c.stroke()
    }
  }
  tap(e:ClickEvent):void {
    const x=this.photo_width*e.x/this.canvas.width,y=this.photo_height*e.y/this.canvas.height
    if(this.grid.length && !this.busy){
      let best=-1,dist=Math.pow(Math.max(this.photo_width,this.photo_height)/this.n*0.65,2)
      for(let i=0;i<this.grid.length;i++){
        const p=this.grid[i],d=(x-p.x)*(x-p.x)+(y-p.y)*(y-p.y)
        if(d<dist){best=i;dist=d}
      }
      if(best>=0){
        const corrected=this.cells.slice()
        corrected[best]=(corrected[best]+1)%3
        this.cells=corrected
      }
    }
    this.draw()
  }
  start():void {
    if(!this.turn || !this.cells.length) return
    const g=new Game(this.n)
    g.cur().turn=this.turn
    g.black='拍照'
    g.white='局面'
    for(let p=0;p<this.cells.length;p++){
      const c=this.cells[p]
      if(c){g.setup.push({p:p,c:c});g.cur().board[p]=c}
    }
    this.review(g)
  }
  count(c:number):number { return this.cells.filter((x:number)=>x===c).length }
  @Builder
  option(name:string,selected:boolean,action:()=>void){
    Button(name).layoutWeight(1).height(42).fontSize(15)
      .backgroundColor(selected?this.accent:$r('app.color.card'))
      .fontColor(selected?Color.White:$r('app.color.ink')).onClick(action)
  }
  build(){
    Scroll(){
      Column({space:16}){
        Row(){
          Button('‹ 首页').backgroundColor($r('app.color.card')).fontColor($r('app.color.ink')).onClick(()=>this.close())
          Blank()
          Text('拍照数子').fontWeight(FontWeight.Bold).fontColor($r('app.color.ink')).fontSize(23)
        }.width('100%')
        Text('自动识别 9、13、19 路。请从正上方拍摄完整棋盘，四角留出空隙。照片只在本机识别，计数不含空地和提子。')
          .fontColor($r('app.color.muted')).fontSize(14).lineHeight(22)
        Row({space:10}){
          this.option('拍摄棋盘',true,()=>{this.select(true)})
          this.option('从相册选取',false,()=>{this.select(false)})
        }.width('100%').enabled(!this.busy)
        if(this.busy){
          Row({space:12}){
            LoadingProgress().width(28).height(28)
            Text('正在定位棋盘并识别棋子…').fontSize(14).fontColor($r('app.color.muted'))
          }
        }
        if(this.errorText){Text(this.errorText).fontColor($r('app.color.ink'))}
        if(this.loaded){
          Row({space:8}){
            ForEach([0,9,13,19],(size:number)=>{
              this.option(size===0?'自动':size+' 路',this.requested===size,()=>{this.recognize(size)})
            })
          }.width('100%').enabled(!this.busy)
          if(this.cells.length){
            Text(this.n+' 路    ● 黑子 '+this.count(1)+'     ○ 白子 '+this.count(2)).fontSize(21).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          }
          Canvas(this.canvas).width('100%').aspectRatio(this.ratio).onReady(()=>this.draw())
            .onSizeChange(()=>this.draw()).onClick((e:ClickEvent)=>this.tap(e))
          if(this.cells.length){
            Text('如有误，可点按交叉点修正（空 → 黑 → 白）。选择下一手，从当前局面复盘，无此前手顺。').fontSize(14).fontColor($r('app.color.muted'))
            Row({space:8}){
              this.option('黑棋先行',this.turn===1,()=>{this.turn=1})
              this.option('白棋先行',this.turn===2,()=>{this.turn=2})
            }.width('100%')
            Button('进入复盘').width('100%').height(48).backgroundColor(this.accent).enabled(this.turn!==0).onClick(()=>this.start())
          }
        }
      }.width('100%').constraintSize({maxWidth:620}).padding(18)
    }.width('100%').height('100%').align(Alignment.Top)
  }
}
