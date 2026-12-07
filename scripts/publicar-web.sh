#!/usr/bin/env bash
# CastroCloud · Publica en Internet SÓ a web de WordPress (HTTPS), por un porto.
#
# Para que Yara edite a web desde a súa casa. O router de Eloy redirixe un
# único porto (por defecto 8443) ao nodo de OPNsense; o nodo pásao á WAN de
# OPNsense, que o leva ao HTTPS de ct-web (Destination NAT) e a nada máis:
#
#   Internet --TCP 58843--> router --> IP flotante (192.168.0.210:8443, o nodo de OPNsense)
#            --> OPNsense (10.99.0.2:8443) --> ct-web (10.10.10.12:443)
#   (o porto público, 58843, escóllese no router; o 8443 é o do nodo)
#
# vmbr2 (a WAN de OPNsense) é local de cada nodo: só funciona no nodo onde
# estea OPNsense. Por iso execútase nos tres nodos e o router apunta á IP
# flotante de scripts/ip-flotante.sh, que keepalived pon sempre no nodo de
# OPNsense (a regra de abaixo colle o porto en calquera IP de vmbr0). Sen a
# IP flotante, o router apunta a pve1 e hai que cambialo a man se a HA move
# OPNsense.
#
# Que garante que non se chegue a outra cousa:
#   - o router só reenvía ese porto (a web de Proxmox, SSH etc. non se ven);
#   - o nodo traduce ese porto a un único destino, a WAN de OPNsense, e
#     OPNsense só o leva a ct-web:443 (Nginx con HTTPS);
#   - o cortalumes do nodo só deixa pasar ese destino desde fóra da rede
#     local (calquera outro tráfico redirixido descártase), e a WAN de
#     OPNsense só ten aberto ese porto;
#   - en WordPress, a persoa ten rol de editora (non instala plugins nin
#     temas), o acceso ten límite de intentos e XML-RPC está pechado.
#
# Execútase como root nos tres nodos, unha vez:
#   ssh root@192.168.0.211 'bash -s' < scripts/publicar-web.sh
#   ssh root@192.168.0.212 'bash -s' < scripts/publicar-web.sh
#   ssh root@192.168.0.213 'bash -s' < scripts/publicar-web.sh
# Para retiralo:  ssh root@192.168.0.211 'bash -s -- --quitar' < scripts/publicar-web.sh
#
# Opcións: PORTO (8443), DESTINO, PORTO_DESTINO e REDE_LOCAL.
# Por defecto, coas VLANs: DESTINO é a WAN de OPNsense (10.99.0.2:8443), que
# fai a súa propia redirección a ct-web, 10.10.10.12:443 (opnsense/LEEME.md).

set -euo pipefail

PORTO="${PORTO:-8443}"
DESTINO="${DESTINO:-10.99.0.2}"
PORTO_DESTINO="${PORTO_DESTINO:-8443}"
REDE_LOCAL="${REDE_LOCAL:-192.168.0.0/24}"
PONTE="${PONTE:-vmbr0}"

[[ $EUID -eq 0 ]] || { echo "ERRO: hai que executalo como root" >&2; exit 1; }

if [[ "${1:-}" == --quitar ]]; then
    systemctl disable -q --now castrocloud-web.service 2>/dev/null || true
    nft delete table ip castrocloud_web 2>/dev/null || true
    rm -f /etc/castrocloud-web.nft /etc/systemd/system/castrocloud-web.service
    echo "==> A web xa non se publica"
    exit 0
fi

cat > /etc/castrocloud-web.nft <<FIN
table ip castrocloud_web
delete table ip castrocloud_web
table ip castrocloud_web {
    # Só este porto, e só cara a ct-web:443
    chain prerouting {
        type nat hook prerouting priority dstnat; policy accept;
        iifname "$PONTE" tcp dport $PORTO dnat to $DESTINO:$PORTO_DESTINO
    }
    # Se a petición vén da propia rede local (probas, ou o router cando se
    # entra pola IP pública desde dentro), ct-web respondería directo e a
    # conexión fallaría: nese caso o nodo pon a súa IP como orixe
    chain postrouting {
        type nat hook postrouting priority srcnat; policy accept;
        ct status dnat ip saddr $REDE_LOCAL ip daddr $DESTINO tcp dport $PORTO_DESTINO masquerade
    }
    # O que veña redirixido de fóra da rede local só pode ir a ct-web:443.
    # Só se mira o sentido de ida: as respostas (ct direction reply) saen do
    # destino, con orixe fóra da rede local cando é a WAN de OPNsense
    # (10.99.0.2), e sen esta condición tamén se descartarían
    chain forward {
        type filter hook forward priority filter; policy accept;
        ct direction reply accept
        ct status dnat ip saddr != $REDE_LOCAL ip daddr $DESTINO tcp dport $PORTO_DESTINO accept
        ct status dnat ip saddr != $REDE_LOCAL drop
    }
}
FIN
nft -f /etc/castrocloud-web.nft

cat > /etc/systemd/system/castrocloud-web.service <<'FIN'
[Unit]
Description=CastroCloud: publicación da web de WordPress por un porto
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/sbin/nft -f /etc/castrocloud-web.nft
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
FIN
systemctl daemon-reload
systemctl enable -q castrocloud-web.service

echo "==> Web publicada: porto $PORTO de $(hostname -s) -> $DESTINO:$PORTO_DESTINO"
nft list table ip castrocloud_web
