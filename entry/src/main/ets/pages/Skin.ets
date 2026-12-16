import { image } from '@kit.ImageKit'
import { resourceManager } from '@kit.LocalizationKit'

export class Skin {
  key:string
  name:string
  constructor(key:string,name:string) { this.key=key; this.name=name }
  file(part:string):string {
    return 'skins/'+this.key+'/'+part+(part==='board' && this.key.startsWith('subtle')?'.jpg':'.png')
  }
}
export const skins:Skin[]=[
  new Skin('shell-slate','蛤碁石'), new Skin('yunzi','云子'), new Skin('jade','青玉'),
  new Skin('antique','古韵'), new Skin('subtle_paper','纸纹'),
  new Skin('subtle_kaya','榧木'), new Skin('subtle_dark','暮色')
]
export class Texture {
  board:image.PixelMap
  black:image.PixelMap
  white:image.PixelMap
  constructor(maps:image.PixelMap[]){ this.board=maps[0];this.black=maps[1];this.white=maps[2] }
}
async function decode(rm:resourceManager.ResourceManager,path:string):Promise<image.PixelMap>{
  let bytes:Uint8Array
  try { bytes=await rm.getRawFileContent(path) } catch(e) { throw Error("读取贴图失败") }
  const src=image.createImageSource(bytes.buffer)
  try {
    const info=await src.getImageInfo()
    const scale=Math.min(1,(path.indexOf('board.')>=0?1344:256)/info.size.width)
    return await src.createPixelMap({desiredSize:{width:Math.round(info.size.width*scale),height:Math.round(info.size.height*scale)}})
  } finally { await src.release() }
}
export async function loadSkin(rm:resourceManager.ResourceManager,id:number):Promise<Texture>{
  const skin=skins[id]
  const maps=await Promise.all(['board','black','white'].map((part:string)=>decode(rm,skin.file(part))))
  return new Texture(maps)
}
export function stone(ctx:CanvasRenderingContext2D,t:Texture,x:number,y:number,d:number,black:boolean):void{
  ctx.fillStyle='#44241558'
  ctx.beginPath()
  ctx.arc(x+d*0.036,y+d*0.055,d*0.47,0,Math.PI*2)
  ctx.fill()
  ctx.drawImage(black?t.black:t.white,x-d*0.49,y-d*0.49,d*0.98,d*0.98)
}
export function cover(ctx:CanvasRenderingContext2D,t:Texture):void {
  const w=ctx.width,h=ctx.height
  if(w<1 || h<1) return
  ctx.drawImage(t.board,0,(h-w)/2,w,w)
  ctx.save()
  ctx.translate(w*0.52,h*0.42)
  ctx.rotate(-0.18)
  const d=w/7.6
  ctx.lineWidth=Math.max(0.8,d*0.026)
  ctx.strokeStyle='#A03C281C'
  ctx.beginPath()
  for(let i=-7;i<=7;i++){
    ctx.moveTo(i*d,-7*d)
    ctx.lineTo(i*d,7*d)
    ctx.moveTo(-7*d,i*d)
    ctx.lineTo(7*d,i*d)
  }
  ctx.stroke()
  ctx.beginPath()
  ctx.arc(-2*d,-d,d*0.083,0,2*Math.PI)
  ctx.fillStyle='#362115'
  ctx.fill()
  const positions:number[][]=[[-3,1,1],[-2,1,0],[-2,0,1],[-1,0,0],[-1,1,1],[0,1,0],[0,-1,0],[1,-1,1],[1,0,1],[2,1,0],[3,-2,1],[-1,-2,1],[2,2,0],[-3,2,0]]
  for(const p of positions) stone(ctx,t,p[0]*d,p[1]*d,d,p[2]===1)
  ctx.restore()
}


