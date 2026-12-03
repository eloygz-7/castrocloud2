# CastroCloud · Engade a pve2 (PC con Windows) o que precisa Ceph:
#
#   - Terceira tarxeta de rede (dentro do nodo, enp0s9), en ponte sobre o cable
#     Ethernet do PC: a rede de Ceph (10.30.0.0/24), unida por cable co equipo
#     de Eloy, onde están pve1 e pve3.
#   - Un disco novo para o OSD de Ceph no porto SATA 6 (dentro, /dev/sdf).
#
# Uso (PowerShell, desde este cartafol, coa MV pve2 APAGADA):
#   powershell -ExecutionPolicy Bypass -File .\preparar-ceph-virtualbox.ps1 -Adaptador "Ethernet"
#
# -Adaptador: nome da tarxeta de cable tal e como o mostra
#   & "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe" list bridgedifs   (liña "Name:")
#   Sen cable pódese usar a wifi: funciona, pero Ceph comparte a wifi co resto.
# -CephGB: tamaño do disco (40 por defecto: con 24 quedaba ao 69 % só cos servidores; é
#   dinámico e só ocupa o que se usa, uns 17 GB cos servidores actuais).

param(
    [string]$Nome = "pve2",
    [int]$CephGB = 40,
    [Parameter(Mandatory = $true)][string]$Adaptador
)

$ErrorActionPreference = "Stop"
$VBox = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$Porto = 6

function Executar { & $VBox @args; if ($LASTEXITCODE -ne 0) { throw "Fallou: VBoxManage $args" } }

if (-not (Test-Path $VBox)) { throw "Non se atopa VBoxManage.exe (está instalado VirtualBox?)" }

$Ponte = (& $VBox list bridgedifs | Select-String "^Name:\s+(.+)$" | ForEach-Object { $_.Matches[0].Groups[1].Value.Trim() })
if ($Ponte -notcontains $Adaptador) {
    Write-Host "Adaptadores dispoñibles:"; $Ponte | ForEach-Object { Write-Host "  $_" }
    throw "O adaptador '$Adaptador' non existe"
}

$Info = & $VBox showvminfo $Nome --machinereadable
$Estado = ($Info | Select-String '^VMState="(.+)"$').Matches[0].Groups[1].Value
if ($Estado -ne "poweroff" -and $Estado -ne "aborted") { throw "$Nome está acesa ($Estado): apágaa antes" }

# 1. Rede de Ceph: adaptador 3 (sempre enp0s9 dentro do nodo), virtio, sen modo promiscuo
Executar modifyvm $Nome --nic3 bridged --bridge-adapter3 $Adaptador --nictype3 virtio --nic-promisc3 deny --cable-connected3 on
Write-Host "==> ${Nome}: tarxeta de Ceph en ponte sobre $Adaptador"

# 2. Disco do OSD no porto 6, no cartafol da MV (o controlador pasa a 7 portos)
$Cartafol = (& $VBox list systemproperties | Select-String "^Default machine folder:\s+(.+)$").Matches[0].Groups[1].Value.Trim()
$Disco = Join-Path $Cartafol "$Nome\$Nome-ceph.vdi"
if ($Info | Select-String -SimpleMatch "`"SATA-$Porto-0`"=`"$Disco`"") {
    Write-Host "==> $Nome xa ten o disco de Ceph"
} else {
    Executar storagectl $Nome --name SATA --portcount 7
    if (-not (Test-Path $Disco)) { Executar createmedium disk --filename $Disco --size ($CephGB * 1024) --format VDI }
    Executar storageattach $Nome --storagectl SATA --port $Porto --device 0 --type hdd --medium $Disco
    Write-Host "==> ${Nome}: disco de Ceph de $CephGB GB no porto $Porto"
}

Write-Host "==> Feito. Arrancar desde a xanela de VirtualBox ou con:"
Write-Host "    & `"$VBox`" startvm $Nome"
