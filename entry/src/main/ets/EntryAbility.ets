import { UIAbility } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import engine from 'libentry.so'

export default class EntryAbility extends UIAbility {
  onWindowStageCreate(stage: window.WindowStage): void {
    try {
      const win=stage.getMainWindowSync()
      const update=():void=>{
        const sys=win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM)
        const nav=win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR)
        AppStorage.setOrCreate('insetTop',sys.topRect.height)
        AppStorage.setOrCreate('insetBottom',Math.max(sys.bottomRect.height,nav.bottomRect.height))
      }
      update()
      win.on('avoidAreaChange',update)
    } catch(e) { console.warn('Window insets unavailable') }
    try {
      stage.loadContent('pages/Index').catch(()=>{ console.error('Failed to load HMGO') })
    } catch(e) { console.error('Unable to open HMGO') }
  }
  onBackground(): void {
    engine.submit('')
    AppStorage.setOrCreate('activeHM', false)
  }
  onForeground(): void {
    AppStorage.setOrCreate('activeHM', true)
  }
}

