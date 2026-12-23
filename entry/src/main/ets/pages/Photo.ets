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
  crop(data:ArrayBuffer,w:number):ArrayBuffer {
    const bytes=new Uint8Array(data),result=new Uint8Array(this.side*this.side*4)
    for(let y=0;y<this.side;y++){
      const offset=((this.y+y)*w+this.x)*4
      result.set(bytes.subarray(offset,offset+this.side*4),y*this.side*4)
    }
    return result.buffer
  }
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
