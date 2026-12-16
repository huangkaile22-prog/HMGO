import { audio } from '@kit.AudioKit'
import { media } from '@kit.MediaKit'
import { resourceManager } from '@kit.LocalizationKit'

export class StoneSound {
  private pool:media.SoundPool|undefined=undefined
  private samples:number[]=[]
  private ready:Set<number>=new Set<number>()
  private next=0
  private closed=false
  private manager:resourceManager.ResourceManager|undefined=undefined
  private names:string[]=['sounds/0.mp3','sounds/1.mp3','sounds/2.mp3','sounds/capture0.mp3']

  async init(manager:resourceManager.ResourceManager):Promise<void>{
    this.manager=manager
    try {
      const pool=await media.createSoundPool(4,{usage:audio.StreamUsage.STREAM_USAGE_GAME,rendererFlags:0})
      if(this.closed){await pool.release();return}
      this.pool=pool
      pool.on('loadComplete',(id:number)=>{this.ready.add(id)})
      pool.on('playFinished',()=>{ console.info('HMGO stone playback finished') })
      pool.on('error',()=>{ console.warn('HMGO sound pool error') })
      for(const name of this.names){
        if(this.closed) return
        const file=await manager.getRawFd(name)
        if(this.closed){await manager.closeRawFd(name);return}
        this.samples.push(await pool.load(file.fd,file.offset,file.length))
      }
    } catch(e){console.warn('HMGO sound loading failed: '+String(e))}
  }

  play(capture:boolean):void {
    const pool=this.pool
    if(!pool || this.closed) return
    const id=this.samples[capture?3:this.next++%3]
    const sample=this.ready.has(id)?id:this.samples[0]
    if(!this.ready.has(sample)) return
    try {
      pool.play(sample,{leftVolume:0.72,rightVolume:0.72,loop:0}).catch(()=>{console.warn('HMGO sound unavailable')})
    } catch(e){console.warn('HMGO sound unavailable')}
  }

  async release():Promise<void>{
    this.closed=true
    try { if(this.pool) await this.pool.release() } catch(e){}
    for(const name of this.names){
      try { if(this.manager) await this.manager.closeRawFd(name) } catch(e){}
    }
  }
}
