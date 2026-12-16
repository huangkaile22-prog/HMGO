export class Options {
  count=5
  perspective=0
  coordinates=true
  lastMove=true
  stars=true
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

const shades:string[]=['#00372F','#005447','#086F5F','#238373','#65B5A3','#91D1BD','#B9E7D5','#E0F9EA']
export function shadeIndex(rank:number,count:number):number {
  return Math.round(7*rank/Math.max(1,count-1))
}
export function marker(rank:number,count:number):string {
  return shades[shadeIndex(rank,count)]
}
export function lettering(rank:number,count:number):string {
  return shadeIndex(rank,count)<4?'#FFFFFF':'#052F29'
}

