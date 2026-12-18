export class Options {
  appearance=0
  tint=0
  showActual=true
  count=5
  perspective=0
  coordinates=true
  lastMove=true
  coordinateStyle=0
  previewLength=16
  reviewVisits=8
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
