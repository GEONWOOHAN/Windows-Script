param(
  [string]$OutRoot = "C:\IR_Collection",
  [switch]$IncludePSLogs,
  [switch]$IncludePrefetch
)

$ErrorActionPreference = "SilentlyContinue"
$hostName = $env:COMPUTERNAME
$ts = (Get-Date).ToString("yyyyMMdd_HHmmss")
$base = Join-Path $OutRoot "${hostName}_${ts}"
New-Item -ItemType Directory -Force -Path $base | Out-Null

function Save-Json($obj, $path) {
  $obj | ConvertTo-Json -Depth 6 | Out-File -FilePath $path -Encoding UTF8
}

$sys = @{
  Hostname = $hostName
  TimeUTC = (Get-Date).ToUniversalTime()
  OS = (Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber,OSArchitecture,LastBootUpTime)
  Users = (Get-LocalUser | Select-Object Name,Enabled,LastLogon)
  Groups = (Get-LocalGroup | Select-Object Name)
  Hotfix = (Get-HotFix | Select-Object HotFixID,InstalledOn,Description)
}
Save-Json $sys (Join-Path $base "00_system.json")

Get-Process | Sort-Object ProcessName | Export-Csv (Join-Path $base "processes.csv") -NoTypeInformation
Get-CimInstance Win32_Service | Select Name,State,PathName,StartMode | Export-Csv (Join-Path $base "services.csv") -NoTypeInformation
schtasks /query /fo LIST /v > (Join-Path $base "scheduled_tasks.txt")

Get-NetTCPConnection | Select LocalAddress,LocalPort,RemoteAddress,RemotePort,State,OwningProcess | Export-Csv (Join-Path $base "net_tcp.csv") -NoTypeInformation
arp -a > (Join-Path $base "arp.txt")
ipconfig /all > (Join-Path $base "ipconfig_all.txt")
route print > (Join-Path $base "route.txt")
Get-DnsClientCache | Export-Csv (Join-Path $base "dns_cache.csv") -NoTypeInformation

$autorunPath = Join-Path $base "autoruns"
New-Item -ItemType Directory -Force -Path $autorunPath | Out-Null
$runKeys = @(
 "HKLM:\Software\Microsoft\Windows\CurrentVersion\Run",
 "HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce",
 "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run",
 "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce",
 "HKLM:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon",
 "HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\System"
)
foreach ($k in $runKeys) {
  if (Test-Path $k) {
    try {
      Get-ItemProperty $k | Out-File -FilePath (Join-Path $autorunPath ((($k -replace "[:\\\s]","_") ) + ".txt"))
    } catch {}
  }
}
dir "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup" -Force | Out-File (Join-Path $autorunPath "startup_programdata.txt")
dir "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup" -Force | Out-File (Join-Path $autorunPath "startup_user.txt")

$logsPath = Join-Path $base "eventlogs"
New-Item -ItemType Directory -Force -Path $logsPath | Out-Null
$channels = @("System","Security","Application","Microsoft-Windows-PowerShell/Operational")
foreach ($ch in $channels) {
  try { wevtutil epl $ch (Join-Path $logsPath ($ch -replace "[/\\]","_") + ".evtx") /ow:true } catch {}
}

if ($IncludePSLogs) {
  $psLog = Join-Path $logsPath "PSHistory"
  New-Item -ItemType Directory -Force -Path $psLog | Out-Null
  try {
    Copy-Item "$env:APPDATA\Microsoft\Windows\PowerShell\PSReadLine\ConsoleHost_history.txt" -Destination (Join-Path $psLog "ConsoleHost_history.txt") -ErrorAction Ignore
  } catch {}
}

$recentPath = Join-Path $base "recent_files"
New-Item -ItemType Directory -Force -Path $recentPath | Out-Null
try {
Get-ChildItem C:\ -Include *.exe,*.dll,*.ps1,*.bat,*.vbs,*.js -Recurse -ErrorAction SilentlyContinue |
  Where-Object { $_.LastWriteTime -gt (Get-Date).AddDays(-7) } |
  Select FullName,Length,CreationTime,LastWriteTime |
  Export-Csv (Join-Path $recentPath "changed_last7days.csv") -NoTypeInformation
} catch {}

$regPath = Join-Path $base "registry_hives"
New-Item -ItemType Directory -Force -Path $regPath | Out-Null
try { reg save HKLM\SAM        (Join-Path $regPath "SAM.hiv")        /y } catch {}
try { reg save HKLM\SYSTEM     (Join-Path $regPath "SYSTEM.hiv")     /y } catch {}
try { reg save HKLM\SOFTWARE   (Join-Path $regPath "SOFTWARE.hiv")   /y } catch {}
try { reg save HKU\.DEFAULT    (Join-Path $regPath "DEFAULT.hiv")    /y } catch {}
try { reg save HKCU            (Join-Path $regPath "NTUSER.DAT")     /y } catch {}

if ($IncludePrefetch) {
  $pfPath = Join-Path $base "prefetch"
  New-Item -ItemType Directory -Force -Path $pfPath | Out-Null
  $sysPF = "$env:SystemRoot\Prefetch"
  if (Test-Path $sysPF) {
    Copy-Item "$sysPF\*.pf" -Destination $pfPath -ErrorAction Ignore
  }
}

systeminfo > (Join-Path $base "systeminfo.txt")
wmic qfe list full > (Join-Path $base "qfe.txt")

$zipPath = Join-Path $OutRoot "${hostName}_${ts}.zip"
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($base, $zipPath)
Write-Host "DONE. Collected to: $zipPath"