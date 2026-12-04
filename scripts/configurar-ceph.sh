#!/usr/bin/env bash
# CastroCloud · Instala e configura Ceph nun nodo de Proxmox VE.
#
# Ceph xunta un disco de cada nodo (un OSD por nodo) nun único almacenamento
# compartido, «ceph-datos», con tres copias de cada dato, unha en cada nodo:
# aguanta a caída dun nodo enteiro sen perder nada e sen parar o servizo.
#
#   Monitores (mon)  pve1, pve2 e pve3: levan o mapa do clúster; con 2 de 3 hai quórum
#   Xestores (mgr)   pve1 (activo) e pve3 (reserva): estatísticas e panel da web
#   OSD              o disco de Ceph de cada nodo (por defecto /dev/sdf)
#   Pool             ceph-datos: size 3, min_size 2, como almacenamento RBD do clúster
#
# Todo vai pola rede de Ceph (10.30.0.0/24, vmbr3), que crea Terraform
# (terraform/ceph.tf). Execútase como root en CADA nodo, unha vez, en orde:
#   pve1 (crea a configuración), despois pve3 e por último pve2:
#     ssh root@192.168.0.211 'bash -s' < scripts/configurar-ceph.sh
# O último nodo, ao ver os tres OSD, crea o pool e o almacenamento. Se se
# volve executar, non repite nada do que xa estea feito.
#
# Opcións: REDE (10.30.0.0/24), DISCO (/dev/sdf), POOL (ceph-datos),
#   XESTORES (pve1,pve3), LENTOS (pve2: o seu OSD non serve lecturas),
#   MEMORIA_OSD (memoria do OSD en bytes; 1 GiB porque os nodos teñen pouca RAM).
#
# Con pve2 como nodo completo (PC novo, terraform pve2_servizos = true), en pve2:
#   ssh root@192.168.0.212 'LENTOS= XESTORES=pve1,pve2,pve3 bash -s' < scripts/configurar-ceph.sh
# crea o seu xestor e o seu OSD volve servir lecturas.

set -euo pipefail

REDE="${REDE:-10.30.0.0/24}"
DISCO="${DISCO:-/dev/sdf}"
POOL="${POOL:-ceph-datos}"
XESTORES="${XESTORES:-pve1,pve3}"
LENTOS="${LENTOS-pve2}"   # «LENTOS=» (baleiro) quere dicir ningún
MEMORIA_OSD="${MEMORIA_OSD:-1073741824}"
NODO="$(hostname -s)"

erro() { echo "ERRO: $*" >&2; exit 1; }
info() { echo "==> $*"; }
na_lista() { [[ ",$2," == *",$1,"* ]]; }   # na_lista ELEMENTO "a,b,c"

[[ $EUID -eq 0 ]] || erro "hai que executalo como root nun nodo de Proxmox"
command -v pveceph >/dev/null || erro "isto non é un nodo de Proxmox VE"

# 0. O nodo ten que ter xa a súa IP na rede de Ceph (vmbr3, de Terraform)
PREFIXO="${REDE%.*}."
ip -4 -o address show | grep -q " inet ${PREFIXO//./\\.}" \
    || erro "o nodo non ten IP en $REDE: primeiro terraform apply -target=proxmox_network_linux_bridge.ceph"

# 1. Paquetes de Ceph (repositorio sen subscrición). pveceph pregunta antes de
#    instalar: as respostas danse con «yes» (sen tubería, por pipefail).
if ! command -v ceph-mon >/dev/null; then
    info "Instalando Ceph (repositorio no-subscription)"
    pveceph install --repository no-subscription < <(yes)
else
    info "Ceph xa está instalado"
fi

# 2. Configuración do clúster de Ceph (/etc/pve/ceph.conf, común aos tres nodos)
if [[ ! -f /etc/pve/ceph.conf ]]; then
    info "Creando a configuración de Ceph coa rede $REDE"
    pveceph init --network "$REDE"
else
    info "A configuración de Ceph xa existe"
fi

# 3. Monitor neste nodo
if [[ ! -d "/var/lib/ceph/mon/ceph-$NODO" ]]; then
    info "Creando o monitor de $NODO"
    pveceph mon create
else
    info "O monitor de $NODO xa existe"
fi

# 4. Xestor (só nos nodos de XESTORES)
if na_lista "$NODO" "$XESTORES" && [[ ! -d "/var/lib/ceph/mgr/ceph-$NODO" ]]; then
    info "Creando o xestor de $NODO"
    pveceph mgr create
fi

# 5. Pouca memoria para os OSD (por defecto Ceph reserva 4 GiB a cada un)
ceph config set osd osd_memory_target "$MEMORIA_OSD"

# 6. OSD co disco de Ceph (ten que estar baleiro: sen particións nin sistema de ficheiros)
osd_do_nodo() { ceph osd ls-tree "$NODO" 2>/dev/null || true; }
if [[ -z "$(osd_do_nodo)" ]]; then
    [[ -b "$DISCO" ]] || erro "non existe $DISCO (mira con: lsblk -o NAME,SIZE,TYPE,FSTYPE)"
    if [[ "$(lsblk -no NAME "$DISCO" | wc -l)" -gt 1 ]] || blkid -p "$DISCO" >/dev/null 2>&1; then
        lsblk -o NAME,SIZE,TYPE,FSTYPE "$DISCO"
        erro "$DISCO non está baleiro. Se de verdade é o disco de Ceph, bórrao con: ceph-volume lvm zap $DISCO --destroy"
    fi
    info "Creando o OSD de $NODO en $DISCO"
    pveceph osd create "$DISCO"
    for _ in $(seq 30); do [[ -n "$(osd_do_nodo)" ]] && break; sleep 2; done
    [[ -n "$(osd_do_nodo)" ]] || erro "o OSD de $NODO non aparece: mira «ceph osd tree»"
else
    info "$NODO xa ten OSD: $(osd_do_nodo | tr '\n' ' ')"
fi

# 7. No nodo lento, o seu OSD garda a copia pero non serve as lecturas
if na_lista "$NODO" "$LENTOS"; then
    for id in $(osd_do_nodo); do
        ceph osd primary-affinity "osd.$id" 0
    done
    info "OSD de $NODO só para copias (primary-affinity 0)"
else
    # Se antes era lento (pve2 no PC vello), volve servir lecturas
    for id in $(osd_do_nodo); do
        ceph osd primary-affinity "osd.$id" 1
    done
fi

# 8. Pool e almacenamento do clúster, cando xa hai tres OSD activos
if ceph osd pool ls | grep -qx "$POOL"; then
    info "O pool $POOL xa existe"
else
    ACTIVOS="$(ceph osd stat -f json | python3 -c 'import json,sys; print(json.load(sys.stdin)["num_up_osds"])')"
    if [[ "$ACTIVOS" -ge 3 ]]; then
        info "Creando o pool $POOL (3 copias) e o almacenamento do clúster"
        pveceph pool create "$POOL" --size 3 --min_size 2 --pg_autoscale_mode on --add_storages 1
    else
        info "Hai $ACTIVOS OSD activos de 3: executa o script nos outros nodos (o último crea o pool)"
    fi
fi

ceph -s
