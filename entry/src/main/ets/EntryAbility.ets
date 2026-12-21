import { UIAbility, Configuration, ConfigurationConstant } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import engine from 'libentry.so'

export default class EntryAbility extends UIAbility {
  private main?:window.Window
  private syncBars(mode?:ConfigurationConstant.ColorMode):void {
    if(mode!==undefined) AppStorage.setOrCreate('darkHM',mode===ConfigurationConstant.ColorMode.COLOR_MODE_DARK)
    const ink=mode===ConfigurationConstant.ColorMode.COLOR_MODE_DARK?'#FFFFFF':'#18171C'
    this.main?.setWindowSystemBarProperties({
      statusBarColor:'#00000000',navigationBarColor:'#00000000',
      statusBarContentColor:ink,navigationBarContentColor:ink
    }).catch(()=>console.warn('System bar appearance unavailable'))
  }
  onConfigurationUpdate(config:Configuration):void {
    this.syncBars(config.colorMode)
  }
  onWindowStageCreate(stage:window.WindowStage):void {
    const win=stage.getMainWindowSync()
    this.main=win
    win.setWindowLayoutFullScreen(true).catch(()=>console.warn('Full screen layout unavailable')).then(()=>{
      const update=():void=>{
        const sys=win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM)
        const nav=win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR)
        const cut=win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT)
        AppStorage.setOrCreate('insetTop',Math.max(sys.topRect.height,cut.topRect.height))
        AppStorage.setOrCreate('insetBottom',Math.max(sys.bottomRect.height,nav.bottomRect.height))
        AppStorage.setOrCreate('insetLeft',Math.max(sys.leftRect.width,cut.leftRect.width))
        AppStorage.setOrCreate('insetRight',Math.max(sys.rightRect.width,cut.rightRect.width))
      }
      win.on('avoidAreaChange',update)
      update()
      this.syncBars(this.context.config.colorMode)
      stage.loadContent('pages/Index').catch(()=>console.error('Failed to load HMGO'))
    })
  }
  onWindowStageDestroy():void { this.main=undefined }
  onBackground(): void {
    engine.submit('')
    AppStorage.setOrCreate('activeHM', false)
  }
  onForeground(): void {
    AppStorage.setOrCreate('activeHM', true)
  }
}

