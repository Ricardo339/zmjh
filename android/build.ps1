#requires -Version 7.0
# Isolated ARM64 playtest or Windows controller build. The portable editor must
# have the corresponding templates. Android also requires the SDK and JDK.
param(
    [string] $ToolRoot = (Join-Path $PSScriptRoot '..\..\_android114'),
    [string] $TestKey = (Join-Path $env:USERPROFILE '.android\debug.keystore'),
    [switch] $WindowsController
)
$ErrorActionPreference = 'Stop'
$repo = (Get-Item -LiteralPath "$PSScriptRoot\..").FullName
$ToolRoot = (Get-Item -LiteralPath $ToolRoot).FullName
$godot = "$ToolRoot\engine\Godot_v4.8-stable_win64_console.exe"
$bt = "$ToolRoot\sdk\build-tools\36.1.0"
$required = @($godot)
if (-not $WindowsController) { $required += @($TestKey, "$bt\zipalign.exe", "$bt\apksigner.bat") }
foreach ($path in $required) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing $path" }
}
$preset = Get-Content -Raw -LiteralPath "$PSScriptRoot\export_presets.cfg"
if ($preset -notmatch '(?m)^version/name="([a-zA-Z0-9.-]+)"') { throw 'Missing Android version' }
$version = $Matches[1]
$stageName = "build-$([guid]::NewGuid().ToString('N'))"
$work = (New-Item -ItemType Directory -Path (Join-Path $ToolRoot $stageName)).FullName
$project = "$work\project"
Write-Host "Staging at $work"
& robocopy "$repo\godot" $project /E /XJ /R:1 /W:1 /NP /NFL /NDL /NJH /NJS /XD .godot .mimosa .v2c tools docs /XF export_presets.cfg
if ($LASTEXITCODE -ge 8) { throw "Copy failed ($LASTEXITCODE)" }
$cfg = Get-Content -Raw -Encoding utf8 -LiteralPath "$repo\godot\project.godot"
$cfg = $cfg -replace '(?m)^config/version="[^"]+"', ('config/version="' + $version + '"')
if ($WindowsController) {
    $preset = Get-Content -Raw -Encoding utf8 -LiteralPath "$repo\godot\export_presets.cfg"
    $preset = $preset.Replace('custom_features=""', 'custom_features="controller_test"').Replace('debug/export_console_wrapper=true','debug/export_console_wrapper=false')
    $preset = $preset.Replace('include_filter="*.bin"', 'include_filter="*.bin,*.json"')
    $preset = $preset -replace '(?m)^export_path="[^"]+"', 'export_path=""'
    $preset | Set-Content -NoNewline -Encoding utf8 -LiteralPath "$project\export_presets.cfg"
} else {
    Copy-Item -Path "$PSScriptRoot\*.svg","$PSScriptRoot\export_presets.cfg" -Destination $project
    $cfg = $cfg.Replace('[application]', "[application]`nconfig/quit_on_go_back=false`nconfig/icon=`"res://android_icon.svg`"").Replace('window/size/mode=2', "window/size/mode=3`nwindow/handheld/orientation=4")
    $cfg=$cfg.Replace('[input]', "[input_devices]`npointing/emulate_mouse_from_touch=true`n`n[input]")
    $cfg=$cfg.Replace('[rendering]', "[rendering]`ntextures/vram_compression/import_etc2_astc=true")
    $cfg = $cfg -replace '(?m)^(ShotRunner|VerifyRunner)=.*\r?\n',''
    $cfg = $cfg.Replace('boot_splash/show_image=false', "boot_splash/show_image=true`nboot_splash/fullsize=true`nboot_splash/bg_color=Color(0.055, 0.085, 0.115, 1)`nboot_splash/image=`"res://assets/ui/pic/bg_title.png`"")
}

function Invoke-ProjectStep([string] $step, [string[]] $arguments) {
    $log = "$work\$step.log"
    Write-Host "Running $step"
    & $godot --headless --path $project @arguments *> $log
    $result = $LASTEXITCODE
    $errors = Select-String -LiteralPath $log -Pattern 'SCRIPT ERROR:|^ERROR:'
    if ($result -ne 0 -or $errors) {
        $errors | Select-Object -First 8 | Out-Host
        throw "$step failed. See $log"
    }
}

# Keep even headless test saves separate from Windows playthroughs.
$configFile = "$project\project.godot"
$testConfig = $cfg.Replace('[application]', "[application]`nconfig/use_custom_user_dir=true`nconfig/custom_user_dir_name=`"ZMJH_AndroidLayoutTests`"")
$testConfig | Set-Content -NoNewline -LiteralPath $configFile -Encoding utf8
Invoke-ProjectStep 'import' @('--import')
foreach ($mode in 'Desktop','Android') {
    $options = @('--quit-after','500','--script',"$PSScriptRoot\check_layout.gd")
    if ($mode -eq 'Desktop') { $options += @('--','--desktop') }
    Invoke-ProjectStep $mode $options
    $summary = Select-String -LiteralPath "$work\$mode.log" -Pattern "$mode layout: [0-9]+ screens, 0 failures"
    if (-not $summary) { throw "No successful layout report for $mode" }
    Write-Host $summary.Line
    $device = if ($mode -eq 'Desktop') { '--desktop' } else { '--mobile' }
    Invoke-ProjectStep "Input-$mode" @('--fixed-fps','60','--quit-after','750','--script',"$PSScriptRoot\check_input.gd",'--',$device)
    $report = Select-String -LiteralPath "$work\Input-$mode.log" -Pattern 'Controller checks [0-9]+, failures 0'
    if (-not $report) { throw "No successful input report for $mode" }
    Write-Host $report.Line
    Invoke-ProjectStep "Map-$mode" @('--fixed-fps','60','--quit-after','1500','--script',"$PSScriptRoot\check_map.gd",'--',$device)
    $report = Select-String -LiteralPath "$work\Map-$mode.log" -Pattern 'Map checks [0-9]+, failures 0'
    if (-not $report) { throw "No successful map report for $mode" }
    Write-Host $report.Line
}
if ($WindowsController) {
    $cfg = $cfg.Replace('[application]', "[application]`nconfig/use_custom_user_dir=true`nconfig/custom_user_dir_name=`"ZMJH-Controller-Test`"")
    $cfg | Set-Content -NoNewline -LiteralPath $configFile -Encoding utf8
    $dir = (New-Item -ItemType Directory -Force -Path "$repo\build\windows-controller").FullName
    $name = "zmjh-v$version-win64"
    Invoke-ProjectStep 'export' @('--export-release','Windows x86_64',"$dir\$name.exe")
    $guide = "$dir\操作说明-$version.txt"
    Copy-Item -LiteralPath "$PSScriptRoot\controls.txt" -Destination $guide
    $files = @("$dir\$name.exe","$dir\$name.pck",$guide)
    foreach ($f in $files) {
        if ((Get-Item -LiteralPath $f).Length -le 0) { throw "Empty file $f" }
    }
    $zip = "$repo\build\$name.zip"
    Compress-Archive -LiteralPath $files -CompressionLevel Optimal -DestinationPath $zip -Force
    $hash = (Get-FileHash -LiteralPath $zip).Hash
    "$hash  $name.zip" | Set-Content -Encoding ascii -LiteralPath "$zip.sha256"
    Write-Host "Created $zip ($hash)"
} else {
    $cfg | Set-Content -NoNewline -LiteralPath $configFile -Encoding utf8
    Invoke-ProjectStep 'export' @('--export-release','Android ARM64',"$work\unsigned.apk")
    & "$bt\zipalign.exe" -P 16 -f 4 "$work\unsigned.apk" "$work\aligned.apk"
    if ($LASTEXITCODE) { throw 'zipalign failed' }
    # Standard Android debug key only. No publishing credentials in this project.
    & "$bt\apksigner.bat" sign --ks $TestKey --ks-key-alias androiddebugkey --ks-pass pass:android --v4-signing-enabled false --out "$work\test.apk" "$work\aligned.apk"
    if ($LASTEXITCODE) { throw 'Signing failed' }
    & "$bt\apksigner.bat" verify --verbose "$work\test.apk"
    if ($LASTEXITCODE) { throw 'Invalid signature' }
    & "$bt\zipalign.exe" -c -P 16 4 "$work\test.apk"
    if ($LASTEXITCODE) { throw 'Invalid alignment' }

    $outDir = (New-Item -ItemType Directory -Force -Path "$repo\build\android").FullName
    $filename = "zmjh-v$version-arm64.apk"
    $apk = Join-Path $outDir $filename
    Copy-Item -LiteralPath "$work\test.apk" -Destination $apk
    $hash = (Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash
    if ($hash -ne (Get-FileHash -LiteralPath "$work\test.apk").Hash) { throw 'APK copy mismatch' }
    "$hash  $filename" | Set-Content -Encoding ascii -LiteralPath "$apk.sha256"
    Write-Host "Verified $apk ($hash)"
    Copy-Item -LiteralPath "$PSScriptRoot\controls.txt" -Destination "$outDir\操作说明-$version.txt"
}
# Only remove this run's disposable copy. Keep logs for diagnostics.
if ((Split-Path -Parent $work) -eq $ToolRoot -and (Split-Path -Leaf $work) -eq $stageName) {
    if (-not $WindowsController) {
        Remove-Item -LiteralPath "$work\unsigned.apk","$work\aligned.apk","$work\test.apk"
    }
    if ((Resolve-Path -LiteralPath $project).Path -eq "$work\project") {
        Remove-Item -LiteralPath $project -Recurse -Force
    }
}
