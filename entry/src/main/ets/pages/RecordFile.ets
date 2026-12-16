import { fileIo as fs } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'

const limit=4*1024*1024

export function decodeRecord(bytes:Uint8Array):string {
  if(!bytes.length) throw Error('棋谱文件为空')
  if(bytes[0]===0xff && bytes[1]===0xfe) return util.TextDecoder.create('utf-16le').decodeToString(bytes)
  if(bytes[0]===0xfe && bytes[1]===0xff) return util.TextDecoder.create('utf-16be').decodeToString(bytes)
  const utf8=util.TextDecoder.create('utf-8').decodeToString(bytes)
  if(utf8.indexOf('\uFFFD')<0) return utf8
  const charset=/CA\s*\[\s*([^\]]+)\]/i.exec(utf8.substring(0,4096))
  const declared=charset?charset[1].trim().toLowerCase():''
  let encoding='gb18030'
  if(['big5','shift_jis','euc-jp','euc-kr','iso-8859-1'].indexOf(declared)>=0) encoding=declared
  try {
    return util.TextDecoder.create(encoding).decodeToString(bytes)
  } catch(e) { throw Error('无法解码棋谱，请使用 UTF-8 编码的 SGF 文件') }
}

// A picker URI grants access through open(). It is not a sandbox file path.
export async function readRecord(uri:string):Promise<string>{
  const file=await fs.open(uri,fs.OpenMode.READ_ONLY)
  try {
    const chunks:Uint8Array[]=[]
    let size=0
    while(size<=limit){
      const buf=new ArrayBuffer(Math.min(65536,limit+1-size))
      const count=await fs.read(file.fd,buf)
      if(count===0) break
      size+=count
      if(size>limit) throw Error('棋谱超过 4 MB')
      chunks.push(new Uint8Array(buf,0,count))
    }
    const bytes=new Uint8Array(size)
    let pos=0
    for(const chunk of chunks){ bytes.set(chunk,pos);pos+=chunk.length }
    return decodeRecord(bytes)
  } finally {
    await fs.close(file)
  }
}
