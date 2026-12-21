export class Options {
  appearance=0
  tint=0
  custom=false
  hue=348
  saturation=65
  brightness=65
  showActual=true
  count=5
  perspective=0
  coordinates=true
  lastMove=true
  coordinateStyle=0
  previewLength=16
  reviewVisits=16
  lossThreshold=5
  model=0
  visits=128
  area=false
  numbers=false
  live=true
  sound=true
}

export function candidateRate(black:number,turn:number,perspective:number):number {
  return perspective===1 && turn===2 ? 1-black : black
}

export function marker(rank:number,count:number):string {
  const alpha=Math.round(255-145*rank/Math.max(1,count-1))
  return '#'+alpha.toString(16)+'182453'
}
export function lettering(rank:number,count:number):string {
  return '#FFFFFF'
}

export function swatch(hue:number,saturation:number,brightness:number):string {
  const channel=(step:number):string=>{
    const angle=(step+hue/60)%6
    const scale=Math.max(0,Math.min(angle,4-angle,1))
    return Math.round(255*brightness/100*(1-saturation/100*scale)).toString(16).padStart(2,'0')
  }
  return '#'+channel(5)+channel(3)+channel(1)
}

// Keep white labels readable even when the selected color is very bright.
export function buttonColor(h:number,s:number,v:number):string {
  const color=swatch(h,s,v)
  const luma=(parseInt(color.slice(1,3),16)*299+parseInt(color.slice(3,5),16)*587+parseInt(color.slice(5,7),16)*114)/1000
  return swatch(h,s,v*Math.min(1,114/Math.max(1,luma)))
}
