#!/usr/bin/env bash
# CastroCloud · VPN WireGuard no equipo de Eloy para que Yara traballe desde a
# súa casa coma se estivese na rede do clúster.
#
# A VPN vai no equipo de Eloy, non en OPNsense: así Yara pode entrar aínda que
# OPNsense estea sen configurar (é unha das cousas que ten que configurar ela).
# Desde a VPN chega a:
#   - os nodos de Proxmox (192.168.0.211-213, web no porto 8006), e desde
#     Proxmox á consola de OPNsense e á de cada contedor;
#   - a rede do cable (192.168.56.0/24): a LAN de OPNsense (192.168.56.2);
#   - as VLANs dos servizos (10.10.0.0/16), cando OPNsense xa as enrute.
# O tráfico de Yara sae co enderezo do equipo de Eloy (NAT): para os nodos e
# para OPNsense é coma se viñese del, e a regra de fábrica de OPNsense que
# permite a súa web desde a LAN déixaa pasar.
#
# Execútase no equipo de Eloy, unha vez, desde a carpeta do proxecto:
#   sudo ENDPOINT=<IP pública ou dominio da casa> ./scripts/vpn-wireguard.sh
# Despois, no router: reenviar un porto UDP público ao 51820 deste equipo. Se
# o porto público non é o 51820, indicalo con PORTO_PUBLICO=..., que é o que
# vai no ficheiro de Yara.
# O ficheiro para Yara queda en vpn/yara.conf (fóra de git): pasarllo por
# privado. Ela impórtao na aplicación oficial de WireGuard.
#
# Para retirala:  sudo ./scripts/vpn-wireguard.sh --quitar
#
# Opcións: PORTO (51820), PORTO_PUBLICO (o mesmo), REDE_VPN (10.99.100),
# INTERFACE (castrocloud).

set -euo pipefail
umask 077   # as claves nunca quedan lexibles por outros usuarios

PORTO="${PORTO:-51820}"
REDE_VPN="${REDE_VPN:-10.99.100}"
INTERFACE="${INTERFACE:-castrocloud}"
ENDPOINT="${ENDPOINT:-IP_PUBLICA_DA_CASA}"
PORTO_PUBLICO="${PORTO_PUBLICO:-$PORTO}"
# Redes ás que Yara chega pola VPN. Os nodos van un a un (/32) para non
# chocar coa rede da casa de Yara, que adoita ser tamén 192.168.0.0/24.
DESTINOS="192.168.0.211/32, 192.168.0.212/32, 192.168.0.213/32, 192.168.56.0/24, 10.10.0.0/16"

DIR="$(cd "$(dirname "$0")/.." && pwd)/vpn"
CONF="/etc/wireguard/$INTERFACE.conf"

erro() { echo "ERRO: $*" >&2; exit 1; }
info() { echo "==> $*"; }
[[ $EUID -eq 0 ]] || erro "hai que executalo con sudo"

if [[ "${1:-}" == --quitar ]]; then
    systemctl disable -q --now "wg-quick@$INTERFACE" 2>/dev/null || true
    rm -f "$CONF" /etc/sysctl.d/90-castrocloud-vpn.conf
    ufw delete allow "$PORTO/udp" >/dev/null 2>&1 || true
    ufw route delete allow in on "$INTERFACE" >/dev/null 2>&1 || true
    info "VPN retirada (as claves seguen en $DIR; bórraas se xa non se usan)"
    exit 0
fi

info "Instalando WireGuard"
command -v wg >/dev/null || { apt-get update -qq && apt-get install -y -qq wireguard-tools; }

# Claves: créanse só a primeira vez (se se repite o script, Yara non ten que
# cambiar o seu ficheiro)
install -d -m 700 "$DIR"
for k in servidor yara; do
    [[ -f "$DIR/$k.key" ]] || { wg genkey > "$DIR/$k.key"; }
    wg pubkey < "$DIR/$k.key" > "$DIR/$k.pub"
done
chmod 600 "$DIR"/*.key

info "Configurando a interface $INTERFACE ($REDE_VPN.1, porto UDP $PORTO)"
install -d -m 700 /etc/wireguard
cat > "$CONF" <<FIN
# CastroCloud: VPN para Yara (scripts/vpn-wireguard.sh)
[Interface]
Address = $REDE_VPN.1/24
ListenPort = $PORTO
PrivateKey = $(cat "$DIR/servidor.key")
# Tráfico de Yara cara ao clúster co enderezo deste equipo (NAT)
PostUp = nft add table ip castrocloud_vpn; nft add chain ip castrocloud_vpn postrouting '{ type nat hook postrouting priority srcnat; }'; nft add rule ip castrocloud_vpn postrouting ip saddr $REDE_VPN.0/24 masquerade
PostDown = nft delete table ip castrocloud_vpn

[Peer]
# Yara
PublicKey = $(cat "$DIR/yara.pub")
AllowedIPs = $REDE_VPN.2/32
FIN
chmod 600 "$CONF"

# O equipo pasa paquetes entre a VPN e as redes do clúster
echo "net.ipv4.ip_forward = 1" > /etc/sysctl.d/90-castrocloud-vpn.conf
sysctl -q -p /etc/sysctl.d/90-castrocloud-vpn.conf

# Cortalumes do equipo (ufw): abrir o porto da VPN e deixar pasar o tráfico
# que entra por ela
# (LC_ALL=C: en galego ou castelán ufw di «Estado: activo»)
if command -v ufw >/dev/null && LC_ALL=C ufw status | grep -q "Status: active"; then
    info "ufw: porto $PORTO/udp e reenvío desde $INTERFACE"
    ufw allow "$PORTO/udp" comment "CastroCloud VPN" >/dev/null
    ufw route allow in on "$INTERFACE" comment "CastroCloud VPN" >/dev/null
fi

systemctl enable -q "wg-quick@$INTERFACE"
systemctl restart "wg-quick@$INTERFACE"

info "Ficheiro de conexión de Yara: $DIR/yara.conf"
cat > "$DIR/yara.conf" <<FIN
# CastroCloud: conexión VPN de Yara (non compartir; só para ela)
[Interface]
PrivateKey = $(cat "$DIR/yara.key")
Address = $REDE_VPN.2/32

[Peer]
PublicKey = $(cat "$DIR/servidor.pub")
Endpoint = $ENDPOINT:$PORTO_PUBLICO
AllowedIPs = $DESTINOS
PersistentKeepalive = 25
FIN
chmod 600 "$DIR/yara.conf"
[[ -n "${SUDO_USER:-}" ]] && chown -R "$SUDO_USER:" "$DIR"

[[ "$ENDPOINT" == IP_PUBLICA_DA_CASA ]] && \
    echo "AVISO: falta a IP pública: cambia IP_PUBLICA_DA_CASA en $DIR/yara.conf"
echo
echo "Falta, a man: no router, porto UDP $PORTO_PUBLICO (público) cara a este equipo, porto $PORTO."
wg show "$INTERFACE"
