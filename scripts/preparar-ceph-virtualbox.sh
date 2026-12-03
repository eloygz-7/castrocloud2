#!/usr/bin/env bash
# CastroCloud · Engade a pve1 e pve3 (equipo de Eloy, Ubuntu) o que precisa Ceph:
#
#   - Terceira tarxeta de rede (dentro do nodo, enp0s9), en ponte sobre o cable
#     Ethernet do equipo: a rede de Ceph (10.30.0.0/24). Un cable directo entre
#     este equipo e o PC con Windows (ou un switch) xunta os tres nodos nela.
#   - Un disco novo para o OSD de Ceph no porto SATA 6 (dentro, /dev/sdf),
#     gardado no disco externo se está montado (como os demais discos).
#
# Para pve2 (PC con Windows) está preparar-ceph-virtualbox.ps1.
#
# Uso:   ./preparar-ceph-virtualbox.sh
#        IFACE_CEPH=enp2s0 CEPH_GB=48 ./preparar-ceph-virtualbox.sh
#
# Variables opcionais:
#   IFACE_CEPH  tarxeta física da rede de Ceph (por defecto eno1, o cable).
#               Sen cable pódese usar a wifi (wlp3s0): funciona, porque cada
#               nodo usa a súa propia MAC, pero Ceph comparte a wifi co resto.
#   CEPH_GB     tamaño do disco de Ceph (32; é dinámico: ocupa o que se usa)
#   PUNTO       onde está montado o disco externo (/mnt/castrocloud)
#
# As MV teñen que estar APAGADAS. Execútase como usuario normal (sen sudo).

set -euo pipefail

IFACE_CEPH="${IFACE_CEPH:-eno1}"
CEPH_GB="${CEPH_GB:-32}"
PUNTO="${PUNTO:-/mnt/castrocloud}"
PORTO=6

erro() { echo "ERRO: $*" >&2; exit 1; }
info() { echo "==> $*"; }

[[ $EUID -ne 0 ]] || erro "execútao como usuario normal (sen sudo): VirtualBox é do teu usuario"
command -v VBoxManage >/dev/null || erro "non se atopa VBoxManage"
VBoxManage list bridgedifs | grep -q "^Name: *${IFACE_CEPH}$" \
    || erro "a interface '$IFACE_CEPH' non aparece en 'VBoxManage list bridgedifs'"

for mv in pve1 pve3; do
    estado="$(VBoxManage showvminfo "$mv" --machinereadable | sed -n 's/^VMState="\(.*\)"/\1/p')"
    [[ "$estado" == poweroff || "$estado" == aborted ]] || erro "$mv está acesa ($estado): apágaa antes"
done

# Os discos van xunto aos outros: no disco externo se está montado
if findmnt -rno TARGET "$PUNTO" >/dev/null; then
    CARTAFOL="$PUNTO/virtualbox"
else
    CARTAFOL="$(VBoxManage list systemproperties | awk -F': +' '/^Default machine folder/ {print $2}')"
    info "O disco externo non está montado: os discos de Ceph van en $CARTAFOL"
fi
mkdir -p "$CARTAFOL"

for mv in pve1 pve3; do
    # 1. Rede de Ceph: adaptador 3 (sempre enp0s9 dentro do nodo), virtio, sen modo promiscuo
    VBoxManage modifyvm "$mv" --nic3 bridged --bridge-adapter3 "$IFACE_CEPH" \
        --nictype3 virtio --nic-promisc3 deny --cable-connected3 on
    info "$mv: tarxeta de Ceph en ponte sobre $IFACE_CEPH"

    # 2. Disco do OSD no porto 6 (o controlador pasa de 6 a 7 portos)
    vdi="$CARTAFOL/$mv-ceph.vdi"
    if VBoxManage showvminfo "$mv" --machinereadable | grep -q "^\"SATA-$PORTO-0\"=\"$vdi\""; then
        info "$mv xa ten o disco de Ceph"
        continue
    fi
    VBoxManage storagectl "$mv" --name SATA --portcount 7
    [[ -f "$vdi" ]] || VBoxManage createmedium disk --filename "$vdi" --size $((CEPH_GB * 1024)) --format VDI >/dev/null
    VBoxManage storageattach "$mv" --storagectl SATA --port "$PORTO" --device 0 --type hdd --medium "$vdi"
    info "$mv: disco de Ceph de $CEPH_GB GB no porto $PORTO"
done

info "Feito. Arrancar (co disco externo xa conectado):"
echo "    VBoxManage startvm pve1 --type headless"
echo "    VBoxManage startvm pve3 --type headless"
