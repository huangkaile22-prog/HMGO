$env:DEVECO_SDK_HOME="C:\Program Files\Huawei\DevEco Studio\sdk"
$env:JAVA_HOME="C:\Program Files\Huawei\DevEco Studio\jbr"
$tools="C:\Program Files\Huawei\DevEco Studio\tools"
$env:Path="$tools\node;$tools\ohpm\bin;$env:JAVA_HOME\bin;$env:Path"
& "$tools\ohpm\bin\ohpm.bat" install
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& "$tools\hvigor\bin\hvigorw.bat" --mode module -p module=entry@default -p product=default assembleHap --no-daemon
exit $LASTEXITCODE
