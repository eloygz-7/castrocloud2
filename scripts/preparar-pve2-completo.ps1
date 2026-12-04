# CastroCloud · Fai de pve2 un nodo completo no PC novo con Windows (16 GB):
#
#   - 6 GB de RAM e 4 núcleos (antes 4 GB e 2: só quórum);
#   - virtualización aniñada, para que poida levar OPNsense se a HA o move;
#   - segunda tarxeta de rede (dentro do nodo, enp0s8, a troncal vmbr1) en
#     ponte sobre o cable Ethernet, o mesmo da rede de Ceph: por el chegan as
#     VLANs desde o equipo de Eloy (scripts/troncal-polo-cable.sh). Modo
#     promiscuo permitido: pasan as MAC dos contedores.
#
# Uso (PowerShell, desde este cartafol, coa MV pve2 APAGADA):
#   powershell -ExecutionPolicy Bypass -File .\preparar-pve2-completo.ps1 -Adaptador "Ethernet"
#
# -Adaptador: a tarxeta do cable (a mesma do adaptador 3, o de Ceph), tal e como
#   a mostra  & "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe" list bridgedifs
#
# A virtualización aniñada non funciona con Hyper-V activo en Windows (a MV
# arranca, pero sen «svm» dentro). Desactivalo como administrador e reiniciar:
#   bcdedit /set hypervisorlaunchtype off
#   e en Seguridade de Windows -> Seguridade do dispositivo -> Illamento do
#   núcleo -> Integridade da memoria: desactivada.

param(
    [string]$Nome = "pve2",
    [int]$RamMB = 6144,
    [int]$Cpus = 4,
    [Parameter(Mandatory = $true)][string]$Adaptador
)

$ErrorActionPreference = "Stop"
$VBox = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"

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

# A RAM que lle queda a Windows
$RamPC = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1MB)
if ($RamPC - $RamMB -lt 4096) { throw "Con $RamMB MB para $Nome, a Windows quedaríanlle menos de 4 GB (o PC ten $RamPC MB)" }

# 1. RAM, CPU e virtualización aniñada
Executar modifyvm $Nome --memory $RamMB --cpus $Cpus --nested-hw-virt on
Write-Host "==> ${Nome}: $RamMB MB, $Cpus núcleos, virtualización aniñada"

# 2. Troncal: adaptador 2 (sempre enp0s8 dentro do nodo), en ponte sobre o cable
Executar modifyvm $Nome --nic2 bridged --bridge-adapter2 $Adaptador --nictype2 virtio --nic-promisc2 allow-all --cable-connected2 on
Write-Host "==> ${Nome}: troncal (enp0s8) en ponte sobre $Adaptador, modo promiscuo"

# 3. Hyper-V: só avisa (cambialo pide administrador e reiniciar o PC)
$Hv = (Get-CimInstance Win32_ComputerSystem).HypervisorPresent
if ($Hv) {
    Write-Host "==> OLLO: Hyper-V está activo. Sen desactivalo, pve2 non poderá levar OPNsense (ver a cabeceira)."
}

Write-Host "==> Feito. Arrancar con:"
Write-Host "    & `"$VBox`" startvm $Nome --type headless"
Write-Host "    Dentro de pve2, «grep -c svm /proc/cpuinfo» debe dar máis de 0."
