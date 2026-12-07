#!/usr/bin/env bash
# CastroCloud · IP flotante para a entrada da web desde Internet (keepalived).
#
# Problema: o router redirixe o porto público a un nodo fixo (pve1), pero a
# entrada da web (publicar-web.sh) só funciona no nodo onde está OPNsense,
# porque a súa WAN (vmbr2, 10.99.0.2) é local de cada nodo. Se cae pve1, a HA
# arranca OPNsense noutro nodo e a web deixa de verse ata cambiar o router.
#
# Solución: unha IP da rede da casa que non é de ningún nodo (IP_FLOTANTE,
# por defecto 192.168.0.210). keepalived corre nos tres nodos e un script
# mira cada 2 s se OPNsense (MV 200) está acesa NESE nodo: só ese nodo pode
# ter a IP. Se a HA move OPNsense, a IP vai detrás en poucos segundos. O
# router redirixe o porto público sempre á IP flotante.
#
#   Internet --porto público--> router --> 192.168.0.210:8443 (o nodo de OPNsense)
#            --> OPNsense (10.99.0.2:8443) --> ct-web (10.10.10.12:443)
#
# keepalived vai en unicast entre os tres nodos (sen multicast, que na wifi
# dá máis problemas) e anuncia a IP con ARP gratuíto coa MAC do propio nodo
# (sen MAC virtual: a wifi en ponte de VirtualBox non deixa pasar MAC alleas).
#
# Execútase como root nos TRES nodos, unha vez (precisa publicar-web.sh e
# configurar-nat.sh xa feitos en cada un):
#   ssh root@192.168.0.211 'bash -s' < scripts/ip-flotante.sh
#   ssh root@192.168.0.212 'bash -s' < scripts/ip-flotante.sh
#   ssh root@192.168.0.213 'bash -s' < scripts/ip-flotante.sh
# Para retiralo:  ... 'bash -s -- --quitar' < scripts/ip-flotante.sh
#
# Opcións: IP_FLOTANTE (192.168.0.210/24; ten que estar fóra do rango DHCP do
#   router), NODOS (IP de vmbr0 dos tres nodos), PONTE (vmbr0),
#   VMID_OPNSENSE (200), VRID (51: identificador VRRP, único na rede).

set -euo pipefail

IP_FLOTANTE="${IP_FLOTANTE:-192.168.0.210/24}"
NODOS="${NODOS:-192.168.0.211 192.168.0.212 192.168.0.213}"
PONTE="${PONTE:-vmbr0}"
VMID_OPNSENSE="${VMID_OPNSENSE:-200}"
VRID="${VRID:-51}"
COMPROBA=/usr/local/sbin/castrocloud-opnsense-aqui
CONF=/etc/keepalived/keepalived.conf

erro() { echo "ERRO: $*" >&2; exit 1; }
info() { echo "==> $*"; }

[[ $EUID -eq 0 ]] || erro "hai que executalo como root"
command -v qm >/dev/null || erro "isto non é un nodo de Proxmox VE"

if [[ "${1:-}" == --quitar ]]; then
    systemctl disable -q --now keepalived 2>/dev/null || true
    rm -f "$CONF" "$COMPROBA"
    ip address del "$IP_FLOTANTE" dev "$PONTE" 2>/dev/null || true
    info "IP flotante retirada de $(hostname -s)"
    exit 0
fi

# 1. A IP deste nodo en vmbr0 e as dos outros dous
PROPIA="$(ip -4 -o address show dev "$PONTE" | awk '{print $4}' | cut -d/ -f1 | grep -vx "${IP_FLOTANTE%/*}" | head -1)"
[[ -n "$PROPIA" ]] || erro "$PONTE non ten IP"
[[ " $NODOS " == *" $PROPIA "* ]] || erro "a IP deste nodo ($PROPIA) non está en NODOS=\"$NODOS\""
OUTROS="$(tr ' ' '\n' <<< "$NODOS" | grep -vx "$PROPIA" | grep -v '^$')"

# 2. keepalived
command -v keepalived >/dev/null || { info "Instalando keepalived"; apt-get install -y keepalived >/dev/null; }

# 3. Comprobación: OPNsense acesa neste nodo (qm só ve as MV do propio nodo)
cat > "$COMPROBA" <<FIN
#!/bin/sh
# CastroCloud (scripts/ip-flotante.sh): sae con 0 se OPNsense está acesa neste nodo
qm status $VMID_OPNSENSE 2>/dev/null | grep -q 'status: running'
FIN
chown root:root "$COMPROBA"; chmod 755 "$COMPROBA"

# 4. Configuración. Se a comprobación falla, o nodo pasa a FAULT e solta a
#    IP: só o nodo de OPNsense pode ser MASTER. ARP gratuíto cada 30 s para
#    que o router e a ponte da wifi de VirtualBox non esquezan onde está.
mkdir -p /etc/keepalived
{
cat <<FIN
# CastroCloud: IP flotante da entrada da web (scripts/ip-flotante.sh)
global_defs {
    router_id castrocloud_$(hostname -s)
    script_user root
    enable_script_security
}

vrrp_script opnsense_aqui {
    script "$COMPROBA"
    interval 2
    fall 2
    rise 2
}

vrrp_instance web {
    state BACKUP
    interface $PONTE
    virtual_router_id $VRID
    priority 100
    advert_int 1
    unicast_src_ip $PROPIA
    unicast_peer {
FIN
for o in $OUTROS; do echo "        $o"; done
cat <<FIN
    }
    virtual_ipaddress {
        $IP_FLOTANTE dev $PONTE label $PONTE:web
    }
    track_script {
        opnsense_aqui
    }
    garp_master_delay 1
    garp_master_repeat 3
    garp_master_refresh 30
}
FIN
} > "$CONF"
chmod 640 "$CONF"

keepalived -t -f "$CONF" || erro "a configuración de keepalived ten erros ($CONF)"
systemctl enable -q keepalived
systemctl restart keepalived
sleep 5

# 5. Estado
if "$COMPROBA"; then
    info "OPNsense está en $(hostname -s): este nodo debe ter ${IP_FLOTANTE%/*}"
else
    info "OPNsense non está en $(hostname -s): este nodo queda de reserva (FAULT)"
fi
ip -4 -o address show dev "$PONTE" | awk '{print "    " $4}'
