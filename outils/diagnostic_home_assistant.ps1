#Requires -RunAsAdministrator
<#
  Conchita WINS - diagnostic de la VM Home Assistant (Hyper-V). LECTURE SEULE : ne modifie rien.
  Écrit tout dans outils\diagnostic_ha.log : état de la VM, services d'intégration, réseau,
  recherche de l'IP par l'adresse MAC (table ARP, même sans services d'intégration), test des ports 80 et 8123 (Home Assistant) et 4357 (page de surveillance).
#>
$ProgressPreference = 'SilentlyContinue'
$Journal = Join-Path $PSScriptRoot 'diagnostic_ha.log'
$NomVM   = 'Home Assistant'
Start-Transcript -Path $Journal -Append | Out-Null
function Etape($t) { Write-Host "`n=== $t ===" -ForegroundColor Yellow }
function Essai($nom, [scriptblock]$bloc) {
    try { & $bloc } catch { Write-Host "  !!  $nom : $_" -ForegroundColor Red }
}
try {
    Etape "Hôte"
    Essai 'OS' { $os = Get-CimInstance Win32_OperatingSystem; "  $($os.Caption) $($os.Version) / démarré le $($os.LastBootUpTime) / RAM libre $([math]::Round($os.FreePhysicalMemory/1MB,1)) Go" }
    Essai 'Hyper-V' { "  Hyper-V : $((Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All).State)" }
    Essai 'Services' { Get-Service vmms, vmcompute -ErrorAction SilentlyContinue | Format-Table Name, Status, StartType -AutoSize | Out-String }

    Etape "VM '$NomVM'"
    $vm = Get-VM -Name $NomVM -ErrorAction Stop
    $vm | Format-List Name, State, Status, Uptime, Generation, ProcessorCount, MemoryAssigned, MemoryStartup, DynamicMemoryEnabled, AutomaticStartAction, AutomaticStartDelay, Heartbeat, Version, Path | Out-String
    Essai 'Firmware' { Get-VMFirmware -VMName $NomVM | Format-List SecureBoot, SecureBootTemplate, PreferredNetworkBootProtocol, @{n='Ordre';e={($_.BootOrder | ForEach-Object { $_.BootType.ToString() + ':' + $_.Device }) -join ' | '}} | Out-String }
    Essai 'Disques' { Get-VMHardDiskDrive -VMName $NomVM | ForEach-Object { $v = Get-VHD $_.Path; "  $($_.Path) / $([math]::Round($v.FileSize/1GB,2)) Go utilisés sur $([math]::Round($v.Size/1GB)) Go / attaché=$($v.Attached)" } }
    Essai 'Intégration' { Get-VMIntegrationService -VMName $NomVM | Format-Table Name, Enabled, PrimaryStatusDescription, SecondaryStatusDescription -AutoSize | Out-String }

    Etape "Réseau de la VM"
    $cartes = @(Get-VMNetworkAdapter -VMName $NomVM)
    $cartes | Format-List Name, SwitchName, Connected, Status, MacAddress, DynamicMacAddressEnabled, IPAddresses | Out-String
    Essai 'Commutateurs' { Get-VMSwitch | Format-List Name, SwitchType, NetAdapterInterfaceDescription, AllowManagementOS | Out-String }
    Essai 'Cartes hôte' { Get-NetAdapter | Format-Table Name, InterfaceDescription, Status, LinkSpeed, MacAddress -AutoSize | Out-String }
    Essai 'IP hôte' { Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike '169.254*' -and $_.IPAddress -ne '127.0.0.1' } | Format-Table InterfaceAlias, IPAddress, PrefixLength -AutoSize | Out-String }
    Essai 'Route' { Get-NetRoute -DestinationPrefix '0.0.0.0/0' | Format-Table InterfaceAlias, NextHop, RouteMetric -AutoSize | Out-String }

    Etape "Recherche de l'IP de la VM par son adresse MAC (table ARP)"
    $candidats = New-Object System.Collections.Generic.List[string]
    foreach ($c in $cartes) { foreach ($ip in $c.IPAddresses) { if ($ip -match '^\d+\.\d+\.\d+\.\d+$') { $candidats.Add($ip) } } }
    $mac = ($cartes | Select-Object -First 1).MacAddress
    if ($mac -and $mac -ne '000000000000') {
        $macTiret = ($mac -replace '(..)(?!$)', '$1-').ToUpper()
        "  MAC de la VM : $macTiret"
        # Remplit la table ARP : ping rapide du sous-réseau de l'hôte (/24)
        $ipHote = (Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1).IPv4Address.IPAddress
        if ($ipHote) {
            $pref = $ipHote -replace '\.\d+$', ''
            "  Balayage de $pref.1-254 (environ 30 s)..."
            $pings = 1..254 | ForEach-Object { (New-Object System.Net.NetworkInformation.Ping).SendPingAsync("$pref.$_", 300) }
            try { [System.Threading.Tasks.Task]::WaitAll($pings) } catch { }
        }
        $arp = Get-NetNeighbor -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.LinkLayerAddress -eq $macTiret }
        if ($arp) { $arp | ForEach-Object { "  Trouvée dans ARP : $($_.IPAddress) ($($_.State))"; $candidats.Add($_.IPAddress) } }
        else { "  MAC absente de la table ARP : la VM n'a probablement pas encore obtenu d'adresse (ou n'est pas sur le réseau)." }
    } else { "  Pas encore d'adresse MAC attribuée (VM jamais démarrée ?)" }

    Etape "Test de Home Assistant (ports 80, 8123, 4357)"
    Essai 'mDNS' { $r = Resolve-DnsName homeassistant.local -ErrorAction Stop; "  homeassistant.local -> $($r.IPAddress -join ', ')"; $r.IPAddress | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' } | ForEach-Object { $candidats.Add($_) } }
    foreach ($h in ($candidats | Select-Object -Unique)) {
        foreach ($port in @(80, 8123, 4357)) {
            $t = Test-NetConnection -ComputerName $h -Port $port -WarningAction SilentlyContinue
            "  $h : ping=$($t.PingSucceeded) port$port=$($t.TcpTestSucceeded)"
            if ($t.TcpTestSucceeded) { Write-Host "  OK  port $port ouvert : http://${h}:$port" -ForegroundColor Green }
        }
    }
    if ($candidats.Count -eq 0) { "  Aucune adresse candidate trouvée." }

    Etape "Derniers événements Hyper-V concernant la VM"
    Essai 'Événements' {
        Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Hyper-V-Worker-Admin', 'Microsoft-Windows-Hyper-V-VMMS-Admin'; StartTime = (Get-Date).AddHours(-3) } -MaxEvents 40 -ErrorAction Stop |
            Where-Object { $_.Message -match [regex]::Escape($NomVM) -or $_.LevelDisplayName -ne 'Information' } |
            Format-Table TimeCreated, Id, LevelDisplayName, @{n='Message';e={($_.Message -split "`n")[0]}} -AutoSize -Wrap | Out-String -Width 220
    }
    Write-Host "`nDiagnostic terminé. Tout est dans outils\diagnostic_ha.log" -ForegroundColor Green
}
catch { Write-Host "`n  !!  ERREUR : $_ (ligne $($_.InvocationInfo.ScriptLineNumber))" -ForegroundColor Red }
finally { Stop-Transcript | Out-Null }
