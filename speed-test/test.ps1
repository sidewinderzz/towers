# Measures how fast the new Towers pictures run on this computer. Nothing is installed: everything, also what Godot keeps for itself, goes
# into the folder this file is in (Documents\towers-speed-test). "test.ps1 -Clean" deletes that folder.
param([switch]$Clean)
$ProgressPreference = "SilentlyContinue"
$d = $PSScriptRoot
if ((Split-Path $d -Leaf) -ne "towers-speed-test") { throw "this file belongs in a folder called towers-speed-test" }
if ($Clean) { Set-Location $env:USERPROFILE; Remove-Item -Recurse -Force $d; "deleted $d"; exit }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
function Fetch($url, $name) {
	if (Test-Path "$d\$name") { return }
	Invoke-WebRequest $url -OutFile "$d\$name.zip" -UseBasicParsing -ErrorAction Stop
	if ($name -eq "godot") {
		$want = "77434f7784af1cdec189904028a8ba1fe491c101d95eed480f9fe09d960eb33c06bd1115b03f5ad70a644315973b869296eb1cc9b8be45940b0acce4a0dd9b7a"
		if ((Get-FileHash "$d\$name.zip" -Algorithm SHA512).Hash -ne $want) { throw "the Godot download does not match its published checksum" }
	}
	Expand-Archive "$d\$name.zip" "$d\$name" -ErrorAction Stop
	"got $name, {0:n0} MB" -f ((Get-Item "$d\$name.zip").Length / 1MB)
}
"--- this computer"
Get-CimInstance Win32_ComputerSystem | ForEach-Object { "{0} {1}" -f $_.Manufacturer, $_.Model }
Get-CimInstance Win32_VideoController | ForEach-Object { "{0}, driver {1}, {2}x{3} at {4} Hz" -f $_.Name, $_.DriverVersion, $_.CurrentHorizontalResolution, $_.CurrentVerticalResolution, $_.CurrentRefreshRate }
Get-CimInstance Win32_Battery | ForEach-Object { "battery {0} percent, plugged in: {1}" -f $_.EstimatedChargeRemaining, ($_.BatteryStatus -ne 1) }
"screen locked: {0}" -f [bool](Get-Process LogonUI -ErrorAction SilentlyContinue)
"--- downloads"
Fetch "https://github.com/godotengine/godot-builds/releases/download/4.8-stable/Godot_v4.8-stable_win64.exe.zip" "godot"
Fetch "https://github.com/sidewinderzz/towers/archive/36f15b4a3755fd15ddc69e8c86b772ff7f22c2af.zip" "new"
Fetch "https://github.com/flyboy-byte/towers/archive/a5492b37fa09bbf228dfe2ff049f13d8374e5690.zip" "old"
$g = (Get-ChildItem "$d\godot" -Filter *console.exe)[0].FullName
# Godot keeps its own files where these two point, so nothing is left behind outside this folder
New-Item -ItemType Directory -Force "$d\data", "$d\empty", "$d\out" | Out-Null
$u = $d.Replace("\", "/")
$env:APPDATA = "$d\data"; $env:LOCALAPPDATA = "$d\data"
Set-Content "$d\empty\project.godot" "config_version=5"
Set-Content "$d\empty\cards.gd" "extends SceneTree`nfunc _initialize() -> void:`n`tquit()"
$cards = @(& $g --verbose --path "$d\empty" -s "$u/empty/cards.gd" --quit 2>&1 | ForEach-Object { "$_" } | Where-Object { $_ -match "^\s*#\d+:" })
"--- graphics cards Godot can use"; $cards
foreach ($v in "new", "old") {
	$f = (Get-ChildItem "$d\$v" -Directory)[0].FullName + "\fight"
	Set-Variable "fight_$v" $f
	& $g --headless --path $f --import 2>&1 | Out-Null
}
$card = @()
function Play($name, $fight, $armies, $rest, $script = "speed.gd") {
	New-Item -ItemType Directory -Force "$d\out\$name" | Out-Null
	"--- $name"
	& $g --path $fight --fullscreen @card -s "$u/$script" -- "res://armies/$($armies[0]).json" "res://armies/$($armies[1]).json" --seed=11 "--out=$u/out/$name" @rest 2>&1 | ForEach-Object { "$_" } | Tee-Object "$d\out\$name\log.txt" | Where-Object { $_ -match "SPEED|ERROR|Vulkan|D3D12" }
}
$ninety = "wall", "hammer"
$many = "big_wall", "big_hammer"
Play "old-90" $fight_old $ninety @("--map=meadow", "--size=medium")
Play "new-90" $fight_new $ninety @("--map=meadow", "--size=medium")
Play "old-144" $fight_old $many @("--map=meadow", "--size=large")
Play "new-144" $fight_new $many @("--map=meadow", "--size=large")
Play "new-wood" $fight_new $ninety @("--map=wood", "--size=medium", "--rounds=1", "--only=0,2")
Play "new-keep" $fight_new @("siege_hold", "siege_storm") @("--map=keep", "--rounds=1", "--only=0,2")
Play "parts-high" $fight_new $many @("--map=meadow", "--size=large", "--quality=high") "parts.gd"
# the graphics built into the processor, if it has any: the nearest thing here to a laptop without a card of its own
$small = $cards | Where-Object { $_ -match "- Supported, Integrated" } | Select-Object -First 1
if ($small -and $cards.Count -gt 1) {
	$small -match "#(\d+)" | Out-Null
	$card = @("--gpu-index", $Matches[1])
	Play "old-90-integrated" $fight_old $ninety @("--map=meadow", "--size=medium", "--rounds=1")
	Play "new-90-integrated" $fight_new $ninety @("--map=meadow", "--size=medium", "--rounds=1", "--only=0,1")
	Play "parts-low-integrated" $fight_new $ninety @("--map=meadow", "--size=medium", "--quality=low") "parts.gd"
}
"--- done. Pictures and numbers are in $d\out"
