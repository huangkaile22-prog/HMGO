import { Square, scoreArea, framePhoto } from './Photo'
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
  @State framing:boolean=true
  @State marks:boolean=true
  @State territory:number[]=[0,0,0]
  private box:Square=new Square(0,0,0)
  private suggested:Square=new Square(0,0,0)
  private original:Square=new Square(0,0,0)
  private hx=0
  private hy=0
  private pixels?:image.PixelMap
  private data:ArrayBuffer=new ArrayBuffer(0)
  private photo_width=0
  private photo_height=0
  private photoInset=0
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
          if(Math.min(size.width,size.height)<128){
            map.release()
            this.errorText='照片尺寸过小，请选用更清晰的原图。'
            return
          }
          const buffer=new ArrayBuffer(map.getPixelBytesNumber())
          try {await map.readPixelsToBuffer(buffer)} catch(e){map.release();throw new Error('Unable to read pixels')}
          if(this.disposed){map.release();return}
          this.suggested=framePhoto(buffer,size.width,size.height)
          this.photoInset=Math.max(0,Math.floor((size.width-size.height)/2))
          this.pixels?.release()
          this.pixels=map
          this.data=buffer
          this.photo_width=size.width
          this.photo_height=size.height
          this.loaded=true
          this.requested=0
        } finally { src.release() }
      } finally { fs.closeSync(file) }
      this.frame(true)
    } catch(e){this.errorText='未能打开照片，请重试或从相册选择。'}
    finally {this.busy=false}
  }
  frame(reset:boolean):void {
    this.turn=0
    this.grid=[]
    this.cells=[]
    this.errorText=''
    this.framing=true
    this.ratio=Math.min(1,this.photo_width/this.photo_height)
    if(reset) this.box=this.suggested
    this.draw()
  }
  beginDrag(e:GestureEvent):void {
    if(!e.fingerList.length) return
    this.original=this.box
    const k=this.photo_width/this.canvas.width
    const x=e.fingerList[0].localX*k-this.box.x,y=e.fingerList[0].localY*k-this.box.y
    const radius=Math.min(this.box.side/3,32*k)
    this.hx=x<radius?-1:x>this.box.side-radius?1:0
    this.hy=y<radius?-1:y>this.box.side-radius?1:0
  }
  drag(e:GestureEvent):void {
    if(this.busy || !this.framing) return
    const k=this.photo_width/this.canvas.width
    this.box=this.original.drag(this.photo_width,Math.max(this.photo_width,this.photo_height),e.offsetX*k,e.offsetY*k,this.hx,this.hy)
    this.draw()
  }
  async recognize(requested:number):Promise<void>{
    if(this.busy) return
    this.busy=true
    this.marks=true
    this.errorText=''
    this.requested=requested
    this.turn=0
    this.grid=[]
    this.cells=[]
    this.draw()
    try {
      const ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
      const model=await ctx.resourceManager.getRawFileContent('hmstone.bin')
      const pixels=this.box.crop(this.data,this.photo_width,this.photoInset)
      const height=pixels.byteLength/(this.box.side*4)
      if(height<128){
        this.frame(false)
        this.errorText='选框内的照片区域过小，请框住完整棋盘。'
        return
      }
      const raw=await engine.scan(pixels,this.box.side,height,requested,model.buffer)
      if(this.disposed) return
      const result=JSON.parse(raw) as ScanResult
      if(!result.size){
        this.frame(false)
        this.errorText='没有找到完整网格。请尽量正对棋盘，拍全四角并避免反光，或指定路数重试。'
        return
      }
      this.framing=false
      this.ratio=1
      this.n=result.size
      this.grid=result.grid
      const inset=Math.max(0,this.photoInset-this.box.y)
      for(const pt of this.grid) pt.y+=inset
      this.cells=result.cells
      this.territory=scoreArea(this.cells,this.n)
      this.draw()
    } catch(e){if(!this.disposed)this.frame(false);this.errorText='识别未完成，请更换照片重试。'}
    finally {this.busy=false}
  }
  draw():void {
    const c=this.canvas
    if(!this.pixels || !c.width || !c.height) return
    c.clearRect(0,0,c.width,c.height)
    const box=this.box
    if(this.framing){
      const k=c.width/this.photo_width,x=box.x*k,y=box.y*k,z=box.side*k
      c.drawImage(this.pixels,0,this.photoInset*k,c.width,this.photo_height*k)
      c.fillStyle='#99000000'
      c.fillRect(0,0,c.width,y)
      c.fillRect(0,y+z,c.width,c.height-y-z)
      c.fillRect(0,y,x,z)
      c.fillRect(x+z,y,c.width-x-z,z)
      c.lineWidth=2
      c.strokeStyle='#FFFFFF'
      c.strokeRect(x,y,z,z)
      for(const a of [x,x+z]){
        for(const b of [y,y+z]){
          c.beginPath()
          c.arc(a,b,9,0,Math.PI*2)
          c.fillStyle='#FFFFFF'
          c.fill()
          c.strokeStyle='#222222'
          c.stroke()
        }
      }
      return
    }
    const zoom=c.width/box.side
    c.drawImage(this.pixels,-box.x*zoom,(this.photoInset-box.y)*zoom,this.photo_width*zoom,this.photo_height*zoom)
    if(!this.marks) return
    const pts=this.grid
    for(let i=0;i<pts.length;i++){
      const pt=pts[i],x=pt.x*zoom,y=pt.y*zoom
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
    const x=this.box.side*e.x/this.canvas.width,y=this.box.side*e.y/this.canvas.height
    if(this.grid.length && this.marks && !this.busy){
      let best=-1,dist=Math.pow(this.box.side/this.n*0.55,2)
      for(let i=0;i<this.grid.length;i++){
        const p=this.grid[i],d=(x-p.x)*(x-p.x)+(y-p.y)*(y-p.y)
        if(d<dist){best=i;dist=d}
      }
      if(best>=0){
        const corrected=this.cells.slice()
        corrected[best]=(corrected[best]+1)%3
        this.cells=corrected
        this.territory=scoreArea(corrected,this.n)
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
        Text('自动识别 9、13、19 路。请从正上方拍摄完整棋盘，四角留出空隙。照片只在本机处理。')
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
              this.option(size===0?'自动':size+' 路',this.requested===size,()=>{if(this.framing)this.requested=size;else this.recognize(size)})
            })
          }.width('100%').enabled(!this.busy)
          if(this.framing){
            Text('确认四角都在框内，最外线留半格空隙。拖动边角可缩放，拖动中间可移动。').fontSize(14).fontColor($r('app.color.ink'))
          } else {
            Column({space:8}){
              ForEach([1,2],(side:number)=>{
                Row(){
                  Text(side===1?'● 黑棋':'○ 白棋').fontSize(16).fontColor($r('app.color.ink'))
                  Blank()
                  Text(this.count(side)+' 子 ＋ '+this.territory[side]+' 空').fontSize(14).fontColor($r('app.color.muted'))
                  Text('  ＝ '+(this.count(side)+this.territory[side])).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
                }.width('100%')
              })
              Text(this.n+' 路 · 未定 '+this.territory[0]+' 点 · 未扣贴目').fontSize(13).fontColor($r('app.color.muted'))
            }.padding(14).backgroundColor($r('app.color.card')).borderRadius(18)
          }
          Stack(){
          Canvas(this.canvas).width('100%').height('100%').onReady(()=>this.draw())
            .onSizeChange(()=>this.draw()).onClick((e:ClickEvent)=>this.tap(e))
          if(this.framing){
            Row().width('100%').height('100%').priorityGesture(PanGesture({distance:2}).onActionStart((e:GestureEvent)=>this.beginDrag(e))
              .onActionUpdate((e:GestureEvent)=>this.drag(e)))
          }
          }.width(this.ratio<0.75?'84%':'100%').aspectRatio(this.ratio)
          if(this.framing){
            Row({space:10}){
              this.option('重置选框',false,()=>this.frame(true))
              this.option('开始识别',true,()=>{this.recognize(this.requested)})
            }.width('100%').enabled(!this.busy)
          } else {
            Row({space:8}){
              this.option('显示标记',this.marks,()=>{this.marks=true;this.draw()})
              this.option('对照原图',!this.marks,()=>{this.marks=false;this.draw()})
              this.option('重新框选',false,()=>this.frame(false))
            }.width('100%').enabled(!this.busy)
          }
          if(this.cells.length){
            Text(this.marks?'请核对棋子并移除死子，点按可切换空 → 黑 → 白 → 空。只计与单方相邻的连通空区。选择下一手，从当前局面复盘，无此前手顺。':'原图仅供对照。切回「显示标记」可点按纠错，已改动的棋子会保留。').fontSize(14).fontColor($r('app.color.muted'))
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
