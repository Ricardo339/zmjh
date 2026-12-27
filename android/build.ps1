# Release & playtest build script for Android ARM64 and Windows x86_64.
# Works in both Windows PowerShell 5.1 and PowerShell 7+.
# Requires Godot 4.8 stable portable editor + matching export templates under $ToolRoot.
param(
    [string] $ToolRoot = (Join-Path $PSScriptRoot '..\..\_android114'),
    [string] $Win7ToolRoot = (Join-Path $PSScriptRoot '..\..\_win7_441'),
    [string] $TestKey = (Join-Path $env:USERPROFILE '.android\debug.keystore'),
    [switch] $WindowsRelease,
    [switch] $WindowsWin7,
    [switch] $WindowsController,
    [switch] $SkipTests
)
$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
function Write-Utf8NoBom([string] $Path, [string] $Content) {
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}
function New-Utf8Zip([string] $ZipPath, [string[]] $FilePaths) {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
    $fs = [System.IO.File]::Open($ZipPath, [System.IO.FileMode]::Create)
    try {
        $arc = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create, $false, [System.Text.Encoding]::UTF8)
        try {
            foreach ($fp in $FilePaths) {
                $entryName = Split-Path -Leaf $fp
                [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($arc, $fp, $entryName, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
            }
        } finally { $arc.Dispose() }
    } finally { $fs.Dispose() }
}

$repo = (Get-Item -LiteralPath "$PSScriptRoot\..").FullName
$ToolRoot = (Get-Item -LiteralPath $ToolRoot).FullName
if ($WindowsWin7) {
    $Win7ToolRoot = (Get-Item -LiteralPath $Win7ToolRoot).FullName
    $godot = "$Win7ToolRoot\engine\Godot_v4.4.1-stable_win64_console.exe"
} else {
    $godot = "$ToolRoot\engine\Godot_v4.8-stable_win64_console.exe"
}
$bt = "$ToolRoot\sdk\build-tools\36.1.0"
$isWindows = $WindowsRelease -or $WindowsWin7 -or $WindowsController
$required = @($godot)
if (-not $isWindows) { $required += @($TestKey, "$bt\zipalign.exe", "$bt\apksigner.bat") }
foreach ($path in $required) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing $path" }
}
$presetText = Get-Content -Raw -LiteralPath "$PSScriptRoot\export_presets.cfg"
if ($presetText -notmatch '(?m)^version/name="([a-zA-Z0-9.-]+)"') { throw 'Missing Android version' }
$version = $Matches[1]
$stageName = "build-$([guid]::NewGuid().ToString('N'))"
$work = (New-Item -ItemType Directory -Path (Join-Path $ToolRoot $stageName)).FullName
$project = "$work\project"
Write-Host "Staging v$version at $work"
& robocopy "$repo\godot" $project /E /XJ /R:1 /W:1 /NP /NFL /NDL /NJH /NJS /XD .godot .mimosa .v2c tools docs /XF export_presets.cfg | Out-Null
if ($LASTEXITCODE -ge 8) { throw "Copy failed ($LASTEXITCODE)" }

$cfg = Get-Content -Raw -Encoding utf8 -LiteralPath "$repo\godot\project.godot"
$cfg = $cfg -replace '(?m)^config/version="[^"]+"', ('config/version="' + $version + '"')
if ($WindowsWin7) {
    $cfg = $cfg.Replace('config/features=PackedStringArray("4.8")', 'config/features=PackedStringArray("4.4")')
}
if ($isWindows) {
    $winPreset = Get-Content -Raw -Encoding utf8 -LiteralPath "$repo\godot\export_presets.cfg"
    if ($WindowsController) {
        $winPreset = $winPreset.Replace('custom_features=""', 'custom_features="controller_test"')
    }
    $winPreset = $winPreset.Replace('debug/export_console_wrapper=true', 'debug/export_console_wrapper=false')
    if ($winPreset -notmatch 'include_filter="[^"]*\.json') {
        $winPreset = $winPreset.Replace('include_filter="*.bin"', 'include_filter="*.bin,*.json"')
    }
    $winPreset = $winPreset -replace '(?m)^export_path="[^"]+"', 'export_path=""'
    Write-Utf8NoBom "$project\export_presets.cfg" $winPreset
} else {
    Copy-Item -Path "$PSScriptRoot\*.svg","$PSScriptRoot\export_presets.cfg" -Destination $project
    $cfg = $cfg.Replace('[application]', "[application]`nconfig/quit_on_go_back=false`nconfig/icon=`"res://android_icon.svg`"").Replace('window/size/mode=2', "window/size/mode=3`nwindow/handheld/orientation=4")
    $cfg = $cfg.Replace('[input]', "[input_devices]`npointing/emulate_mouse_from_touch=true`n`n[input]")
    $cfg = $cfg.Replace('[rendering]', "[rendering]`ntextures/vram_compression/import_etc2_astc=true")
    $cfg = $cfg -replace '(?m)^(ShotRunner|VerifyRunner)=.*\r?\n',''
    $cfg = $cfg.Replace('boot_splash/show_image=false', "boot_splash/show_image=true`nboot_splash/fullsize=true`nboot_splash/bg_color=Color(0.055, 0.085, 0.115, 1)`nboot_splash/image=`"res://assets/ui/pic/bg_title.png`"")
}

function Invoke-ProjectStep([string] $step, [string[]] $arguments) {
    $log = "$work\$step.log"
    Write-Host "Running $step"
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $godot --headless --path $project @arguments *> $log
    $result = $LASTEXITCODE
    $ErrorActionPreference = $prev
    $errors = Select-String -LiteralPath $log -CaseSensitive -Pattern 'SCRIPT ERROR:|^ERROR:'
    if ($WindowsWin7) {
        $errors = $errors | Where-Object { $_.Line -notmatch 'resources still in use at exit' }
    }
    if ($result -ne 0 -or $errors) {
        $errors | Select-Object -First 8 | Out-Host
        throw "$step failed (exit=$result). See $log"
    }
}

# Keep headless test saves separate from real playthroughs.
$configFile = "$project\project.godot"
$testConfig = $cfg.Replace('[application]', "[application]`nconfig/use_custom_user_dir=true`nconfig/custom_user_dir_name=`"ZMJH_AndroidLayoutTests`"")
Write-Utf8NoBom $configFile $testConfig
# Godot 4.8 cold OGG reimport can occasionally hit a native heap race (0xC0000374 / 0xC0000005);
# re-running --import resumes cleanly from already-imported files in .godot/imported.
for ($impAttempt = 1; $impAttempt -le 3; $impAttempt++) {
    try {
        Invoke-ProjectStep 'import' @('--import')
        break
    } catch {
        if ($impAttempt -lt 3 -and $_.Exception.Message -match 'exit=(-1073740940|-1073741819)') {
            Write-Host "Import hit intermittent native crash on attempt $impAttempt; resuming remaining assets..."
            continue
        }
        throw
    }
}
if (-not $SkipTests -and (Test-Path -LiteralPath "$PSScriptRoot\check_layout.gd")) {
    $modes = if ($WindowsWin7) { @('Desktop') } else { @('Desktop','Android') }
    foreach ($mode in $modes) {
        $options = @('--quit-after','1200','--script',"$PSScriptRoot\check_layout.gd")
        if ($mode -eq 'Desktop') { $options += @('--','--desktop') }
        Invoke-ProjectStep $mode $options
        $summary = Select-String -LiteralPath "$work\$mode.log" -Pattern "$mode layout: [0-9]+ screens, 0 failures"
        if (-not $summary) { throw "No successful layout report for $mode" }
        Write-Host $summary.Line
        $device = if ($mode -eq 'Desktop') { '--desktop' } else { '--mobile' }
        if (Test-Path -LiteralPath "$PSScriptRoot\check_input.gd") {
            Invoke-ProjectStep "Input-$mode" @('--fixed-fps','60','--quit-after','1000','--script',"$PSScriptRoot\check_input.gd",'--',$device)
            $report = Select-String -LiteralPath "$work\Input-$mode.log" -Pattern 'Controller checks [0-9]+, failures 0'
            if (-not $report) { throw "No successful input report for $mode" }
            Write-Host $report.Line
        }
        if (Test-Path -LiteralPath "$PSScriptRoot\check_map.gd") {
            Invoke-ProjectStep "Map-$mode" @('--fixed-fps','60','--quit-after','1500','--script',"$PSScriptRoot\check_map.gd",'--',$device)
            $report = Select-String -LiteralPath "$work\Map-$mode.log" -Pattern 'Map checks [0-9]+, failures 0'
            if (-not $report) { throw "No successful map report for $mode" }
            Write-Host $report.Line
        }
    }
}

if ($WindowsRelease) {
    # Standard release build: default user data dir (compatible with v1.1.4 saves).
    Write-Utf8NoBom $configFile $cfg
    $dir = (New-Item -ItemType Directory -Force -Path "$repo\build").FullName
    $exePath = "$dir\逐梦江湖行-重制版.exe"
    $pckPath = "$dir\逐梦江湖行-重制版.pck"
    Invoke-ProjectStep 'export' @('--export-release','Windows x86_64',$exePath)
    $guide = "$dir\操作说明-$version.txt"
    Copy-Item -LiteralPath "$PSScriptRoot\controls.txt" -Destination $guide
    $files = @($exePath, $pckPath, $guide)
    foreach ($f in $files) {
        if ((Get-Item -LiteralPath $f).Length -le 0) { throw "Empty file $f" }
    }
    $name = "zmjh-v$version-win64"
    $zip = "$dir\$name.zip"
    New-Utf8Zip $zip $files
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
    Write-Utf8NoBom "$zip.sha256" ("$hash  $name.zip`n")
    Write-Host "Created $zip ($hash)"
} elseif ($WindowsWin7) {
    # Windows 7 SP1+ universal 64-bit build via Godot 4.4.1 (zero Win8+ static PE imports).
    Write-Utf8NoBom $configFile $cfg
    $dir = (New-Item -ItemType Directory -Force -Path "$repo\build\windows-win7").FullName
    $exePath = "$dir\逐梦江湖行-重制版.exe"
    $pckPath = "$dir\逐梦江湖行-重制版.pck"
    Invoke-ProjectStep 'export' @('--export-release','Windows x86_64',$exePath)
    $guide = "$dir\操作说明-$version.txt"
    Copy-Item -LiteralPath "$PSScriptRoot\controls.txt" -Destination $guide
    $files = @($exePath, $pckPath, $guide)
    foreach ($f in $files) {
        if ((Get-Item -LiteralPath $f).Length -le 0) { throw "Empty file $f" }
    }
    $name = "zmjh-v$version-win7-win64"
    $zip = "$repo\build\$name.zip"
    New-Utf8Zip $zip $files
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
    Write-Utf8NoBom "$zip.sha256" ("$hash  $name.zip`n")
    Write-Host "Created $zip ($hash)"
} elseif ($WindowsController) {
    $cfg = $cfg.Replace('[application]', "[application]`nconfig/use_custom_user_dir=true`nconfig/custom_user_dir_name=`"ZMJH-Controller-Test`"")
    Write-Utf8NoBom $configFile $cfg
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
    New-Utf8Zip $zip $files
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
    Write-Utf8NoBom "$zip.sha256" ("$hash  $name.zip`n")
    Write-Host "Created $zip ($hash)"
} else {
    Write-Utf8NoBom $configFile $cfg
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
    if ($hash -ne (Get-FileHash -LiteralPath "$work\test.apk" -Algorithm SHA256).Hash) { throw 'APK copy mismatch' }
    Write-Utf8NoBom "$apk.sha256" ("$hash  $filename`n")
    Write-Host "Verified $apk ($hash)"
    Copy-Item -LiteralPath "$PSScriptRoot\controls.txt" -Destination "$outDir\操作说明-$version.txt"
}

# Only remove this run's disposable copy. Keep logs for diagnostics.
if ((Split-Path -Parent $work) -eq $ToolRoot -and (Split-Path -Leaf $work) -eq $stageName) {
    if (-not $isWindows) {
        Remove-Item -LiteralPath "$work\unsigned.apk","$work\aligned.apk","$work\test.apk" -ErrorAction SilentlyContinue
    }
    if ((Resolve-Path -LiteralPath $project).Path -eq "$work\project") {
        Remove-Item -LiteralPath $project -Recurse -Force
    }
}
