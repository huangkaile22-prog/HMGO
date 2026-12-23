export class Square {
  x:number
  y:number
  side:number
  constructor(x:number,y:number,side:number){
    this.x=x
    this.y=y
    this.side=side
  }
  drag(w:number,h:number,dx:number,dy:number,hx:number,hy:number):Square {
    if(hx===0 || hy===0){
      return new Square(Math.round(Math.max(0,Math.min(w-this.side,this.x+dx))),
        Math.round(Math.max(0,Math.min(h-this.side,this.y+dy))),this.side)
    }
    const ax=this.x+(hx<0?this.side:0),ay=this.y+(hy<0?this.side:0)
    const maxSide=Math.min(hx<0?ax:w-ax,hy<0?ay:h-ay)
    const side=Math.round(Math.min(maxSide,Math.max(128,this.side+(dx*hx+dy*hy)/2)))
    return new Square(ax-(hx<0?side:0),ay-(hy<0?side:0),side)
  }
  crop(data:ArrayBuffer,w:number,margin:number=0):ArrayBuffer {
    const top=Math.max(0,this.y-margin),bottom=Math.min(data.byteLength/(4*w),this.y+this.side-margin)
    const bytes=new Uint8Array(data),result=new Uint8Array(this.side*Math.max(0,bottom-top)*4)
    for(let y=top;y<bottom;y++){
      const offset=(y*w+this.x)*4
      result.set(bytes.subarray(offset,offset+this.side*4),(y-top)*this.side*4)
    }
    return result.buffer
  }
}

// A landscape photograph can contain a board wider than the image height.
// Keep the selection square on screen but never feed the letterbox to the scanner.
export function framePhoto(data:ArrayBuffer,w:number,h:number):Square {
  const box=suggestSquare(data,w,h)
  if(w<=h) return box
  if(box.side>=h*0.78) return new Square(0,0,w)
  return new Square(box.x,box.y+Math.floor((w-h)/2),box.side)
}

// Use broad, contiguous bands of wood color to suggest a crop. A narrow toolbar
// or a few warm pixels outside the board should not move the handles.
function woodBand(projection:number[],step:number,shortSide:number):number[] {
  const sums=new Array<number>(projection.length).fill(0)
  let peak=0
  for(let i=0;i<projection.length;i++){
    for(let j=Math.max(i-2,0);j<=Math.min(i+2,projection.length-1);j++) sums[i]+=projection[j]
    peak=Math.max(peak,sums[i])
  }
  const threshold=Math.max(0.35*shortSide/step,peak*0.24)
  let first=0,last=-3,start=0,end=0
  for(let i=0;i<sums.length;i++){
    if(sums[i]<=threshold) continue
    if(i-last>2) first=i
    last=i
    if(i+1-first>end-start){start=first;end=i+1}
  }
  return [start*step,end*step]
}

export function suggestSquare(data:ArrayBuffer,w:number,h:number):Square {
  const shortSide=Math.min(w,h)
  const fallback=new Square(Math.floor((w-shortSide)/2),Math.floor((h-shortSide)/2),shortSide)
  if(shortSide<128 || data.byteLength!==w*h*4) return fallback
  const bytes=new Uint8Array(data)
  const step=Math.max(1,Math.floor(shortSide/120)),offset=Math.floor(step/2)
  const cols=new Array<number>(Math.ceil((w-offset)/step)).fill(0)
  const rows=new Array<number>(Math.ceil((h-offset)/step)).fill(0)
  for(let y=offset,iy=0;y<h;y+=step,iy++){
    for(let x=offset,ix=0;x<w;x+=step,ix++){
      let r=0,g=0,b=0
      // Average a 3x3 patch to reduce color fringes in photos of screens.
      for(let v=y-1;v<=y+1;v++){
        const row=Math.max(0,Math.min(v,h-1))*w
        for(let u=x-1;u<=x+1;u++){
          const j=4*(row+Math.max(0,Math.min(u,w-1)))
          r+=bytes[j];g+=bytes[j+1];b+=bytes[j+2]
        }
      }
      if(r-b>Math.max(144,(r+g+b)*0.05) && r>g+18 && g>b+45){
        rows[iy]++
        cols[ix]++
      }
    }
  }
  const xx=woodBand(cols,step,shortSide),yy=woodBand(rows,step,shortSide)
  const dx=xx[1]-xx[0],dy=yy[1]-yy[0]
  // Monochrome boards and uncertain outlines keep the full centered square.
  if(Math.min(dx,dy)<Math.max(shortSide*0.30,Math.max(dx,dy)*0.65)) return fallback
  const side=Math.min(shortSide,Math.max(128,Math.round(Math.max(dx,dy)*1.055)))
  return new Square(Math.max(0,Math.min(w-side,Math.floor((xx[0]+xx[1]-side)/2))),
    Math.max(0,Math.min(h-side,Math.floor((yy[0]+yy[1]-side)/2))),side)
}

// Count empty components bordered by exactly one color. Unsettled regions remain neutral.
export function scoreArea(cells:number[],n:number):number[] {
  const seen=new Array<boolean>(cells.length).fill(false)
  const area=[0,0,0]
  for(let start=0;start<cells.length;start++){
    if(cells[start] || seen[start]) continue
    const queue=[start]
    seen[start]=true
    let colors=0,edges=0
    for(let i=0;i<queue.length;i++){
      const p=queue[i]
      if(p%n===0) edges|=1
      if(p%n===n-1) edges|=2
      if(p<n) edges|=4
      if(p>=cells.length-n) edges|=8
      for(const j of [p-n,p+n,p%n===0?-1:p-1,p%n===n-1?-1:p+1]){
        if(j<0 || j>=cells.length) continue
        if(cells[j]) colors|=cells[j]
        else if(!seen[j]){
          queue.push(j)
          seen[j]=true
        }
      }
    }
    area[colors===3 || edges===15?0:colors]+=queue.length
  }
  return area
}
