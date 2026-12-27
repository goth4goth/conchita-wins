<#
  Test du réseau (installer_home_assistant.ps1) avec un faux Windows / Hyper-V : ne touche à rien.
  Lancer :  pwsh -File tests/test_reseau.ps1
#>
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot '../outils/installer_home_assistant.ps1'
$global:rate = 0
if (-not $env:SystemDrive) { $env:SystemDrive = '/tmp' }
function Verif($nom, $obtenu, $attendu) {
    if ("$obtenu" -eq "$attendu") { Write-Host "OK    $nom" } else { $global:rate++; Write-Host "ECHEC $nom : obtenu '$obtenu', attendu '$attendu'" }
}
function Nouveau($h) {
    $global:E = @{ VMSw = 'HA Câble'; Sw = @('Default Switch', 'HA Câble'); Nic = 'Realtek PCIe GbE Family Controller #2'; IPv4 = $false; Vms = $true; CableUp = $true
        Valorant = $false; IpVM = '172.26.80.9'; Proxy = $null; Regle = $false; Actions = @(); Tache = 'ancienne'; Crash = 0; BoxOK = $true; AutreVM = $false; Occupe = $false }
    foreach ($k in $h.Keys) { $global:E[$k] = $h[$k] }
}
function Note($t) { $global:E.Actions += $t }
function CableLibre { ($global:E.Sw -notcontains 'HA Câble') -and $global:E.IPv4 -and $global:E.CableUp -and $global:E.BoxOK }

# --- faux Windows ---
function global:Start-Sleep { }
function global:Get-Date { $global:Horloge = $global:Horloge.AddSeconds(7); $global:Horloge }
$global:Horloge = [datetime]'2026-12-27T10:00:00'
function global:Start-Transcript { param($Path, [switch]$Append) Note "journal:$(Split-Path $Path -Leaf)" }
function global:Stop-Transcript { }
function global:Import-Module { }
function global:Get-VM { param($Name) [pscustomobject]@{ Name = $Name; State = 'Running'; AutomaticStartAction = 'Start'; AutomaticStartDelay = 30; Heartbeat = 'OK' } }
function global:Start-VM { param($Name) Note 'start-vm' }
function global:Stop-VM { param($Name, [switch]$Force) Note 'stop-vm'; if ($global:E.IpApresRedemarrage) { $global:E.IpVM = $global:E.IpApresRedemarrage } }
function global:Get-VMSwitch { param($Name, $SwitchType)
    foreach ($s in $global:E.Sw) {
        if ($Name -and $s -ne $Name) { continue }
        $type = if ($s -eq 'Default Switch') { 'Internal' } else { 'External' }
        if ($SwitchType -and $type -ne $SwitchType) { continue }
        [pscustomobject]@{ Name = $s; SwitchType = $type; NetAdapterInterfaceDescription = $(if ($type -eq 'External') { $global:E.Nic } else { '' }) } } }
function global:New-VMSwitch { Note 'NEW-VMSWITCH' }
function global:Set-VMSwitch { Note 'SET-VMSWITCH' }
function global:Remove-VMSwitch { param($Name, [switch]$Force) Note "retire:$Name"; $global:E.Sw = @($global:E.Sw | Where-Object { $_ -ne $Name }) }
function global:Get-VMNetworkAdapter { param($VMName, [switch]$All)
    [pscustomobject]@{ VMName = 'Home Assistant'; SwitchName = $global:E.VMSw; MacAddress = '00155D860801'; IPAddresses = @(if ($global:E.IpVM) { $global:E.IpVM }); IsManagementOs = $false }
    if ($All -and $global:E.AutreVM) { [pscustomobject]@{ VMName = 'Autre'; SwitchName = 'HA Câble'; IsManagementOs = $false } } }
function global:Disconnect-VMNetworkAdapter { param($VMName) Note 'debranche' }
function global:Connect-VMNetworkAdapter { param($VMName, $SwitchName) Note "vm->$SwitchName"; $global:E.VMSw = $SwitchName }
function global:Get-NetAdapter { param($Name, $InterfaceIndex, $InterfaceDescription, [switch]$Physical)
    $l = @([pscustomobject]@{ Name = 'Ethernet 2'; InterfaceDescription = $global:E.Nic; ifIndex = 5; Status = $(if ($global:E.CableUp) { 'Up' } else { 'Disconnected' }); LinkSpeed = '1 Gbps'; PhysicalMediaType = '802.3' }
        [pscustomobject]@{ Name = 'Wi-Fi 2'; InterfaceDescription = 'TP-Link Wireless'; ifIndex = 27; Status = 'Up'; LinkSpeed = '144 Mbps'; PhysicalMediaType = 'Native 802.11' })
    $l | Where-Object { (-not $Name -or $_.Name -eq $Name) -and (-not $InterfaceIndex -or $_.ifIndex -eq $InterfaceIndex) } }
function global:Get-NetIPAddress { param($InterfaceIndex, $AddressFamily)
    if ($InterfaceIndex -eq 5 -and (CableLibre)) { [pscustomobject]@{ IPAddress = '192.168.0.226'; PrefixLength = 24 } }
    if ($InterfaceIndex -eq 27) { [pscustomobject]@{ IPAddress = '192.168.0.166'; PrefixLength = 24 } } }
function global:Get-NetConnectionProfile { }
function global:Get-NetIPInterface { }
function global:Get-NetAdapterBinding { param($Name, $ComponentID)
    [pscustomobject]@{ Enabled = $(if ($ComponentID -eq 'vms_pp') { $global:E.Vms } else { $global:E.IPv4 }) } }
function global:Enable-NetAdapterBinding { param($Name, $ComponentID) Note "lie:$Name"; if ($ComponentID -eq 'ms_rspndr') { $global:E.IPv4 = $true } }
function global:Disable-NetAdapterBinding { param($Name, $ComponentID) Note "delie:$Name/$ComponentID"; $global:E.Vms = $false }
function global:Restart-NetAdapter { param($Name, $Confirm) Note "redemarre:$Name" }
function global:Get-NetNeighbor { }
function global:Resolve-DnsName { throw 'introuvable' }
function global:Get-Process { param($Name) if ($global:E.Valorant) { [pscustomobject]@{ StartTime = $global:Horloge.AddMinutes(-20) } } }
function global:Get-ItemProperty { if ($global:E.Proxy) { [pscustomobject]@{ '0.0.0.0/8123' = $global:E.Proxy } } }
function global:netsh { $global:LASTEXITCODE = 0; $a = @{}; $args | Where-Object { $_ -match '=' } | ForEach-Object { $k, $v = $_ -split '='; $a[$k] = $v }; $global:E.Proxy = "$($a.connectaddress)/$($a.connectport)"; Note "proxy:$($global:E.Proxy)" }
function global:Get-NetTCPConnection { if ($global:E.Occupe) { 1 } }
function global:Get-Service { [pscustomobject]@{ StartType = 'Automatic'; Status = 'Running' } }
function global:Get-NetFirewallRule { if ($global:E.Regle) { 1 } }
function global:New-NetFirewallRule { param($Name, $DisplayName, $Direction, $Action, $Protocol, $LocalPort, $RemoteAddress, $Profile) Note "parefeu:$RemoteAddress"; $global:E.Regle = $true }
function global:Find-NetRoute { param($RemoteIPAddress) if (CableLibre) { [pscustomobject]@{ NextHop = '192.168.0.1'; InterfaceIndex = 5; InterfaceAlias = 'Ethernet 2' } } else { [pscustomobject]@{ NextHop = '192.168.0.1'; InterfaceIndex = 27; InterfaceAlias = 'Wi-Fi 2' } } }
function global:Invoke-WebRequest { param($Uri, [switch]$UseBasicParsing, $TimeoutSec)
    $ok = $global:E.IpVM -and $global:E.VMSw -eq 'Default Switch' -and ($Uri -eq "http://$($global:E.IpVM)/" -or ($global:E.Proxy -eq "$($global:E.IpVM)/80" -and $Uri -match '^http://192\.168\.0\.(226|166):8123/$'))
    if ($ok) { [pscustomobject]@{ StatusCode = 200; Content = '<title>Home Assistant</title>' } } else { throw 'pas de réponse' } }
function global:Get-CimInstance { [pscustomobject]@{ LastBootUpTime = [datetime]'2026-12-27T09:00:00' } }
function global:Get-WinEvent { param($FilterHashtable, $MaxEvents) if ($FilterHashtable.Id -contains 10400) { for ($i = 0; $i -lt $global:E.Crash; $i++) { [pscustomobject]@{ TimeCreated = $global:Horloge.AddMinutes(-1); Message = 'Realtek PCIe GbE' } } } }
function global:Get-ScheduledTask { [pscustomobject]@{ State = $(if ($global:E.Tache -eq 'arretee') { 'Disabled' } else { 'Ready' }); Actions = @([pscustomobject]@{ Arguments = 'x' }) } }
function global:Stop-ScheduledTask { Note 'tache-stop' }
function global:New-ScheduledTaskAction { param($Execute, $Argument) $Argument }
function global:New-ScheduledTaskTrigger { param([switch]$Once, $At, $RepetitionInterval, [switch]$AtStartup) [pscustomobject]@{ Repetition = $null; Delay = $null } }
function global:New-ScheduledTaskPrincipal { }
function global:New-ScheduledTaskSettingsSet { }
function global:Register-ScheduledTask { param($TaskName, $Action, $Trigger, $Principal, $Settings, [switch]$Force) Note 'tache-neuve'; $global:E.Tache = 'neuve' }

# Copie du script ; la vraie connexion TCP est remplacée (l'adresse de la VM est fictive).
$tmp = Join-Path ([IO.Path]::GetTempPath()) "conchita_test_$PID"
New-Item -ItemType Directory -Force $tmp | Out-Null
$code = [IO.File]::ReadAllText($src)
$code = [regex]::Replace($code, '(?s)function Port-Ouvert.*?\r?\n}\r?\n', "function Port-Ouvert(`$ip, `$port) { `$ip -eq `$global:E.IpVM -and `$port -eq 80 -and `$global:E.VMSw -eq 'Default Switch' }`n")
$copie = Join-Path $tmp 'installer.ps1'
[IO.File]::WriteAllText($copie, $code)
function Jouer($options) {
    Remove-Item (Join-Path $tmp '*.txt') -ErrorAction SilentlyContinue
    Set-Content (Join-Path $tmp 'home_assistant_adresse.txt') 'http://homeassistant.local:8123'   # adresse périmée
    $global:Sortie = (& $copie @options *>&1 | Out-String)
    if ($env:VOIR) { Write-Host $global:Sortie }
    $global:A = $global:E.Actions -join ' '
}
$R = @{ Reseau = $true }; $T = @{ ReseauSeulement = $true }

try {
    Nouveau @{}; Jouer $R
    Verif 'réparation : VM sur le Default Switch' $E.VMSw 'Default Switch'
    Verif 'réparation : HA Câble retiré' ($E.Sw -join ',') 'Default Switch'
    Verif 'réparation : tâche remplacée AVANT le retrait' ($A.IndexOf('tache-neuve') -lt $A.IndexOf('retire:HA')) True
    Verif 'réparation : PC sur Ethernet' ($Sortie -match "Ton PC utilise l'Ethernet \('Ethernet 2', 1 Gbps, 192.168.0.226\)") True
    Verif 'réparation : redirection posée' $E.Proxy '172.26.80.9/80'
    Verif 'réparation : pare-feu réseau local' ($A -match 'parefeu:LocalSubnet') True
    Verif 'réparation : téléphone OK' ($Sortie -match 'Depuis le téléphone.*http://192.168.0.226:8123') True
    Verif 'réparation : aucune erreur' ($Sortie -match '!!') False
    $E.Actions = @(); Jouer $R
    Verif 'relance : rien de touché sur les cartes' ($A -match 'retire|lie:|redemarre|vm->|proxy:') False

    Nouveau @{ Valorant = $true }; Jouer $R
    Verif 'Valorant ouvert : bilan seulement' $A 'journal:ethernet_et_ha.log'
    Nouveau @{ Valorant = $true; Sw = @('Default Switch'); VMSw = 'Default Switch'; IPv4 = $true; Vms = $false; Proxy = '172.26.80.9/80' }; Jouer $R
    Verif 'Valorant sans plantage : réglé' ($Sortie -match "c'est réglé") True
    Verif 'bilan : adresse du PC qui répond vraiment' ($Sortie -match 'sur ce PC : http://172\.26\.80\.9\s') True
    Nouveau @{ Valorant = $true; Sw = @('Default Switch'); VMSw = 'Default Switch'; IPv4 = $true; Vms = $false; Tache = 'arretee' }; Jouer $R
    Verif 'Valorant ouvert, rien d''installé : dit quoi faire, ne modifie rien' (($Sortie -match 'pas encore installé') -and ($Sortie -match 'est désactivée') -and $A -eq 'journal:ethernet_et_ha.log') True
    $E.Crash = 3; Jouer $R
    Verif 'Valorant avec plantages : signalé' ($Sortie -match 'a planté 3 fois') True

    Nouveau @{ Sw = @('Default Switch'); VMSw = 'Default Switch' }; Jouer $R
    Verif 'commutateur déjà parti mais carte bloquée : réparée' ($Sortie -match "utilise l'Ethernet") True
    Nouveau @{ BoxOK = $false }; Jouer $R
    Verif 'box sans adresse : signalé, HA marche' (($Sortie -match "toujours pas d'adresse") -and ($Sortie -match 'Home Assistant marche')) True
    Verif 'box sans adresse : jamais de commutateur recréé' ($A -match 'VMSWITCH') False
    Nouveau @{ IpVM = $null; IpApresRedemarrage = '172.26.80.20' }; Jouer $R
    Verif 'VM sans adresse : redémarrée puis OK' $E.Proxy '172.26.80.20/80'
    Nouveau @{ AutreVM = $true }; Jouer $R
    Verif 'commutateur utilisé par une autre VM : gardé et signalé' (($E.Sw -contains 'HA Câble') -and $Sortie -match 'est encore là') True
    Nouveau @{ Occupe = $true }; Jouer $R
    Verif 'port 8123 du PC occupé : pas de redirection' $E.Proxy ''

    $ok = @{ Sw = @('Default Switch'); VMSw = 'Default Switch'; IPv4 = $true; Vms = $false; Proxy = '172.26.80.9/80'; Regle = $true }
    Nouveau $ok; Jouer $T
    Verif 'tâche : tout va bien = silencieuse' $A ''
    Nouveau ($ok + @{ IpVM = '172.20.0.5' }); Jouer $T
    Verif 'tâche : nouvelle adresse de la VM suivie' $A 'journal:reseau_auto.log proxy:172.20.0.5/80'
    Nouveau ($ok + @{ IpVM = $null }); Jouer $T
    Verif 'tâche : HA en démarrage = silencieuse' $A ''
    Nouveau @{ Valorant = $true }; Jouer $T
    Verif 'tâche : ne touche jamais aux cartes ni aux commutateurs' ($A -match 'retire|VMSWITCH|lie:|redemarre') False
    Verif 'tâche : ramène la VM' $E.VMSw 'Default Switch'
    Verif 'code : aucun commutateur externe créé' ($code -match 'New-VMSwitch|Set-VMSwitch') False
} finally { Remove-Item -Recurse -Force $tmp }
if ($global:rate) { Write-Host "$($global:rate) ECHEC(S)"; exit 1 } else { Write-Host 'TOUS LES TESTS PASSENT' }
