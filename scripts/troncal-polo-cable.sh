#!/usr/bin/env bash
# CastroCloud · Leva a troncal (vmbr1: rede de administración e VLANs) ao cable
# entre o equipo de Eloy e o PC con Windows, para que chegue tamén a pve2.
#
# Ata agora a troncal era a rede «só anfitrión» vboxnet0, que só existe dentro
# deste equipo (pve1, pve3 e o propio equipo, 192.168.56.1). Este script:
#   1. pasa o adaptador 2 de pve1 e pve3 (enp0s8 dentro) a ponte sobre o cable
#      (eno1, o mesmo da rede de Ceph), co modo promiscuo permitido. Faise en
#      quente (controlvm): non hai que apagar os nodos, só se perden uns
#      segundos de rede nos servidores;
#   2. dá ao equipo a IP 192.168.56.1 no cable e a ruta ás VLANs por OPNsense
#      (perfil de NetworkManager «castrocloud-troncal»: queda ao reiniciar);
#   3. leva vboxnet0 a outra rede (192.168.57.0/24) e apaga o seu DHCP, para
#      que non haxa dúas rutas a 192.168.56.0/24 nin volva o DHCP que pisaba a
#      IP de OPNsense (documentos/Incidencias.md).
#
# Polo cable van daquela, sen etiqueta, Ceph (10.30.0.0/24) e administración
# (192.168.56.0/24), e con etiqueta as VLANs 10, 20 e 30: redes distintas no
# mesmo cable, como nun switch sen VLAN de xestión.
#
# Execútase como usuario normal (pide sudo para a rede do equipo):
#   ./scripts/troncal-polo-cable.sh            (aplicar)
#   ./scripts/troncal-polo-cable.sh --volver   (volver a vboxnet0)
#
# Opcións: IFACE (eno1), IP_EQUIPO (192.168.56.1/24), OPNSENSE (192.168.56.2),
#   VLANS (10.10.0.0/16).

set -euo pipefail

IFACE="${IFACE:-eno1}"
IP_EQUIPO="${IP_EQUIPO:-192.168.56.1/24}"
OPNSENSE="${OPNSENSE:-192.168.56.2}"
VLANS="${VLANS:-10.10.0.0/16}"
PERFIL="castrocloud-troncal"
NODOS=(pve1 pve3)

erro() { echo "ERRO: $*" >&2; exit 1; }
info() { echo "==> $*"; }

command -v VBoxManage >/dev/null || erro "non se atopa VBoxManage"
command -v nmcli >/dev/null || erro "precisa NetworkManager (nmcli)"
[[ $EUID -ne 0 ]] || erro "executalo como o usuario das MV, sen sudo"

acesa() { VBoxManage showvminfo "$1" --machinereadable | grep -q '^VMState="running"'; }

# Cambia o adaptador 2 en quente se a MV está acesa; se non, na configuración
adaptador2() {
    local mv="$1"; shift
    if acesa "$mv"; then
        VBoxManage controlvm "$mv" nic2 "$@"
        VBoxManage controlvm "$mv" nicpromisc2 allow-all
    else
        case "$1" in
            bridged)  VBoxManage modifyvm "$mv" --nic2 bridged --bridge-adapter2 "$2" --nic-promisc2 allow-all ;;
            hostonly) VBoxManage modifyvm "$mv" --nic2 hostonly --host-only-adapter2 "$2" --nic-promisc2 allow-all ;;
        esac
    fi
}

if [[ "${1:-}" == --volver ]]; then
    for mv in "${NODOS[@]}"; do adaptador2 "$mv" hostonly vboxnet0; info "$mv: troncal en vboxnet0"; done
    sudo nmcli connection delete "$PERFIL" 2>/dev/null || true
    VBoxManage hostonlyif ipconfig vboxnet0 --ip 192.168.56.1 --netmask 255.255.255.0
    sudo ip route replace "$VLANS" via "$OPNSENSE"
    info "Volveu a vboxnet0 (a ruta ás VLANs pérdese ao reiniciar)"
    exit 0
fi

ip link show "$IFACE" >/dev/null 2>&1 || erro "non existe a interface $IFACE (IFACE=...)"
[[ "$(cat "/sys/class/net/$IFACE/speed" 2>/dev/null)" == 1000 ]] \
    || info "OLLO: $IFACE non está a 1000 Mb/s (cable mal conectado?)"

# 1. Nodos: troncal polo cable
for mv in "${NODOS[@]}"; do
    adaptador2 "$mv" bridged "$IFACE"
    info "$mv: troncal (enp0s8) en ponte sobre $IFACE"
done

# 2. vboxnet0 fóra do camiño: outra rede e sen DHCP
VBoxManage hostonlyif ipconfig vboxnet0 --ip 192.168.57.1 --netmask 255.255.255.0
VBoxManage dhcpserver modify --interface=vboxnet0 --disable 2>/dev/null || true
info "vboxnet0 pasa a 192.168.57.1, sen DHCP"

# 3. O equipo no cable: IP de administración e ruta ás VLANs
if nmcli -t -f NAME connection show | grep -qx "$PERFIL"; then
    sudo nmcli connection modify "$PERFIL" ipv4.addresses "$IP_EQUIPO" ipv4.routes "$VLANS $OPNSENSE"
else
    sudo nmcli connection add type ethernet ifname "$IFACE" con-name "$PERFIL" \
        ipv4.method manual ipv4.addresses "$IP_EQUIPO" ipv4.routes "$VLANS $OPNSENSE" \
        ipv6.method disabled connection.autoconnect yes connection.autoconnect-priority 10
fi
sudo nmcli connection up "$PERFIL" >/dev/null
info "Equipo: ${IP_EQUIPO%/*} en $IFACE, ruta $VLANS por $OPNSENSE"

# 4. Comprobar
sleep 3
for d in "$OPNSENSE" 10.10.10.12 10.10.20.11; do
    if ping -c2 -W2 "$d" >/dev/null; then info "ping $d: ben"; else info "ping $d: FALLA"; fi
done
for mv in "${NODOS[@]}"; do
    VBoxManage showvminfo "$mv" --machinereadable | grep -E '^(nic2|bridgeadapter2)=' | sed "s/^/    $mv: /"
done
