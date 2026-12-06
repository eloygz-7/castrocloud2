#!/usr/bin/env bash
# CastroCloud · Leva a troncal (vmbr1, con todas as VLANs) a pve2 por un túnel
# VXLAN sobre a rede de Ceph (10.30.0.0/24).
#
# Por que: o controlador Realtek do PC con Windows de pve2 quita a etiqueta
# 802.1Q das tramas que recibe (aínda con «Prioridade e VLAN» desactivada),
# así que as VLANs non chegan a pve2 polo cable (documentos/Incidencias.md).
# Dentro do túnel as tramas, coa súa etiqueta, viaxan en paquetes UDP
# normais (porto 4789), que Windows non toca.
#
# Topoloxía sen bucles: o túnel só une pve1 e pve2.
#   pve1: vmbr1 = enp0s8 (cable, chega a pve3 e ao equipo) + vxtroncal
#   pve2: vmbr1 = vxtroncal (só)
#   pve3: vmbr1 = enp0s8
# Os portos de vmbr1 ponos Terraform (rede.tf, var.tunel_troncal); este script
# só crea a interface vxtroncal en /etc/network/interfaces e lévantaa. Ten que
# ir nese ficheiro e non en interfaces.d/: a API de Proxmox só acepta como
# porto dun bridge as interfaces que ve nel.
#
# MTU 1500 coma o resto da troncal: o túnel engade 50 bytes e o paquete
# exterior fragméntase se non cabe (sen «dev» na VXLAN, o núcleo permíteo).
# Máis lento para tramas grandes, pero os contedores non cambian.
#
# Execútase como root en pve1 e en pve2, cada un apuntando ao outro, ANTES do
# terraform apply que pon o túnel como porto de vmbr1:
#   ssh root@192.168.0.211 'REMOTO=10.30.0.12 bash -s' < scripts/troncal-vxlan.sh
#   ssh root@192.168.0.212 'REMOTO=10.30.0.11 bash -s' < scripts/troncal-vxlan.sh
# Sen vxlan-local-tunnelip (Proxmox non o admite xunto con vxlan-remoteip):
# a IP de orixe sae da ruta á rede de Ceph.
# Para retiralo (primeiro quitar o túnel de vmbr1 en Terraform):
#   ... 'bash -s -- --quitar' < scripts/troncal-vxlan.sh

set -euo pipefail

NOME="${NOME:-vxtroncal}"
VNI="${VNI:-100}"
FICHEIRO=/etc/network/interfaces
MARCA="# CastroCloud: túnel VXLAN da troncal (scripts/troncal-vxlan.sh)"

[[ $EUID -eq 0 ]] || { echo "ERRO: hai que executalo como root" >&2; exit 1; }

# Quita o bloque do túnel: da marca ata a primeira liña en branco
quitar_bloque() {
    rm -f "/etc/network/interfaces.d/$NOME"   # onde o deixaba a primeira versión
    sed -i "\\%^$MARCA\$%,/^\$/d" "$FICHEIRO"
}

if [[ "${1:-}" == --quitar ]]; then
    ifdown "$NOME" 2>/dev/null || ip link del "$NOME" 2>/dev/null || true
    quitar_bloque
    echo "==> $NOME retirado"
    exit 0
fi

: "${REMOTO:?Falta REMOTO (a IP do outro extremo na rede de Ceph)}"

ping -c1 -W2 "$REMOTO" >/dev/null || { echo "ERRO: non se chega a $REMOTO pola rede de Ceph" >&2; exit 1; }

cp "$FICHEIRO" "$FICHEIRO.antes-vxlan"
quitar_bloque
{
    echo "$MARCA"
    echo "auto $NOME"
    echo "iface $NOME"
    echo "	vxlan-id $VNI"
    echo "	vxlan-remoteip $REMOTO"
    echo "	mtu 1500"
    echo
} >> "$FICHEIRO"

ifreload -a
ip -d link show "$NOME" | grep -q "vxlan id $VNI" || { echo "ERRO: $NOME non quedou creado" >&2; exit 1; }
echo "==> $NOME: VXLAN $VNI cara a $REMOTO (porto de vmbr1 desde Terraform)"
