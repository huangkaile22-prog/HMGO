$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$hap=Join-Path $PSScriptRoot '../entry/build/default/outputs/default/entry-default-unsigned.hap'
$archive=[IO.Compression.ZipFile]::OpenRead($hap)
try {
  foreach ($abi in 'arm64-v8a','x86_64'){
    foreach ($lib in 'libentry.so','libc++_shared.so'){
      $name="libs/$abi/$lib"
      if($archive.GetEntry($name).Length -lt 100000){ throw "Missing $name" }
    }
  }
  foreach ($name in 'quick.bin.gz','net.bin.gz','stone.bin','KifuCam-LICENSE.txt'){
    $stream=$archive.GetEntry("resources/rawfile/$name").Open()
    try { $packed=(Get-FileHash -InputStream $stream -Algorithm SHA256).Hash } finally { $stream.Dispose() }
    $source=(Get-FileHash (Join-Path $PSScriptRoot "../entry/src/main/resources/rawfile/$name")).Hash
    if($source -ne $packed){ throw "Model mismatch $name" }
    Write-Output "$name $packed"
  }
  if(!$archive.GetEntry('ets/modules.abc')){throw 'ArkTS bytecode missing'}
  Write-Output 'PASS: both native ABIs, ArkTS bytecode and model checksums'
} finally { $archive.Dispose() }
