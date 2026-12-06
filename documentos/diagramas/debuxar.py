#!/usr/bin/env python3
"""CastroCloud · Debuxa as figuras 1, 2 e 3 do documento do proxecto (Pillow).

Uso:  python3 documentos/diagramas/debuxar.py [cartafol_de_saída]
Xera diagrama-rede-fisica.png, diagrama-rede-loxica.png e diagrama-servizos.png
(2000 px de ancho, 200 ppp), cos mesmos nomes que levan dentro do .docx
(word/media/), para substituílas sen tocar o XML do documento.
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

SAIDA = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
FONTES = "/usr/share/fonts/truetype/dejavu/"

def fonte(tam, negra=False):
    return ImageFont.truetype(FONTES + ("DejaVuSans-Bold.ttf" if negra else "DejaVuSans.ttf"), tam)

# Cores (as das figuras orixinais)
AZUL, AZUL_F = "#11607e", "#e1eef4"
GRIS, GRIS_F = "#4a545c", "#f0f3f4"
LARANXA, LARANXA_F = "#9a5a00", "#fdf0dc"
MORADO, MORADO_F = "#5b3a8c", "#eee8f5"
VERDE, VERDE_F = "#2c6b3a", "#e3f0e5"
TEXTO = "#1d2327"


class Lenzo:
    def __init__(self, ancho, alto, titulo):
        self.im = Image.new("RGB", (ancho, alto), "white")
        self.d = ImageDraw.Draw(self.im)
        self.d.text((40, 28), titulo, font=fonte(32, True), fill=AZUL)

    def caixa(self, x0, y0, x1, y1, titulo=None, liñas=(), cor=AZUL, fondo=AZUL_F,
              tam_tit=26, tam=21, grosor=3, cor_tit=None, cor_texto=TEXTO, salto=30):
        self.d.rounded_rectangle((x0, y0, x1, y1), radius=14, fill=fondo, outline=cor, width=grosor)
        y = y0 + 14
        if titulo:
            self.d.text((x0 + 16, y), titulo, font=fonte(tam_tit, True), fill=cor_tit or cor)
            y += tam_tit + 12
        for l in liñas:
            self.d.text((x0 + 16, y), l, font=fonte(tam), fill=cor_texto)
            y += salto

    def barra(self, x0, y0, x1, y1, texto, cor, fondo, tam=26):
        self.d.rectangle((x0, y0, x1, y1), fill=fondo, outline=cor, width=2)
        self.d.text((x0 + 18, (y0 + y1) // 2), texto, font=fonte(tam, True), fill=cor, anchor="lm")

    def liña(self, puntos, cor=GRIS, grosor=4):
        self.d.line(puntos, fill=cor, width=grosor)

    def trazos(self, x0, y, x1, cor, grosor=4, trazo=18, oco=12):
        x = x0
        while x < x1:
            self.d.line((x, y, min(x + trazo, x1), y), fill=cor, width=grosor)
            x += trazo + oco

    def frecha(self, x, y0, y1, cor):
        """Frecha vertical de y0 a y1 (a punta en y1, cara arriba ou abaixo)"""
        s = 1 if y1 > y0 else -1
        self.d.line((x, y0, x, y1 - 14 * s), fill=cor, width=3)
        self.d.polygon([(x - 8, y1 - 16 * s), (x + 8, y1 - 16 * s), (x, y1)], fill=cor)

    def nota(self, y, liñas, tam=21):
        for l in liñas:
            self.d.text((40, y), l, font=fonte(tam), fill=GRIS)
            y += 40

    def gardar(self, nome):
        self.im.save(SAIDA / nome, dpi=(200, 200))


def rede_fisica():
    c = Lenzo(2000, 1180, "Rede física da mostra funcional")
    c.caixa(800, 90, 1200, 180, "Internet", ["(router da wifi, 192.168.0.1)"], GRIS, GRIS_F)
    c.liña((1000, 180, 1000, 250))
    c.barra(40, 250, 1960, 300, "Wifi da casa · 192.168.0.0/24 · acceso aos nodos", GRIS, GRIS_F)
    # Equipos
    c.caixa(40, 350, 1360, 1010, "Equipo Linux (32 GB de RAM) · VirtualBox", cor=AZUL, fondo="white", tam_tit=27)
    c.caixa(1400, 350, 1960, 1010, "Equipo Windows (16 GB)", cor=AZUL, fondo="white", tam_tit=27)
    for x in (260, 680, 1120, 1680):
        c.liña((x, 300, x, 420))
    nodo = dict(cor=AZUL, fondo=AZUL_F)
    c.caixa(70, 420, 450, 700, "pve1 · .211", ["8 GB de RAM · OSD de Ceph", "PBS principal", "OPNsense (VM 200)", "ct-nextcloud"], **nodo)
    c.caixa(490, 420, 870, 700, "pve3 · .213", ["8 GB de RAM · OSD de Ceph", "PBS secundario", "ct-web, ct-servizos", "servidores do IaaS"], **nodo)
    c.caixa(910, 420, 1330, 700, "Administración", ["Terraform e Ansible", "scripts de Bash", "192.168.0.69 (wifi)", "192.168.56.1 (troncal)"], GRIS, GRIS_F, cor_tit=GRIS)
    c.caixa(1430, 420, 1930, 700, "pve2 · .212", ["8 GB de RAM · OSD de Ceph", "PBS secundario", "ct-zabbix"], **nodo)
    # Cable entre os dous equipos: Ceph e troncal
    for x in (260, 680, 1120, 1680):
        c.liña((x, 700, x, 760), cor=MORADO)
    c.barra(70, 760, 1930, 810, "Cable Ethernet 1 Gb/s: rede de Ceph (10.30.0.0/24) e troncal con VLANs (vmbr1)", MORADO, MORADO_F, tam=22)
    # Túnel VXLAN pve1 <-> pve2
    c.trazos(260, 840, 1680, LARANXA)
    c.liña((260, 810, 260, 840), cor=LARANXA)
    c.liña((1680, 810, 1680, 840), cor=LARANXA)
    c.d.text((300, 852), "túnel VXLAN pve1 ↔ pve2 pola rede de Ceph: leva as VLANs a pve2",
             font=fonte(19, True), fill=LARANXA)
    # Disco USB
    c.caixa(70, 895, 870, 990, "Disco externo USB de 750 GB", ["sistema e discos de copias de pve1 e pve3 (Ceph no disco interno)"],
            LARANXA, LARANXA_F, tam_tit=24, tam=19)
    c.nota(1040, ["Os tres nodos forman un clúster de Proxmox VE (3 votos) e de Ceph (3 copias de cada dato), e os tres levan servizos.",
                  "Na produción, cada nodo sería un servidor físico conectado por cable a un switch con VLANs."])
    c.gardar("diagrama-rede-fisica.png")


def rede_loxica():
    c = Lenzo(2000, 1220, "Rede lóxica: OPNsense enruta e filtra as VLANs")
    c.caixa(760, 90, 1240, 180, "Internet", ["vía NAT do nodo (vmbr2)"], GRIS, GRIS_F)
    c.frecha(1000, 180, 250, GRIS)
    c.caixa(820, 250, 1180, 320, "WAN 10.99.0.2/30", [], GRIS, GRIS_F, tam_tit=22)
    c.liña((1000, 320, 1000, 340), grosor=3)
    c.caixa(700, 340, 1300, 510, "OPNsense (VM 200)", ["cortalumes e enrutador", "NAT de saída das VLANs", "alta dispoñibilidade nos tres nodos"],
            LARANXA, LARANXA_F, tam_tit=28, tam=24, salto=34)
    redes = [
        (40, "Administración", ["sen etiqueta", "192.168.56.0/24", "", "OPNsense .2", "equipo de admin. .1"], GRIS, GRIS_F),
        (530, "VLAN 10 · Servizos", ["10.10.10.0/24", "pasarela .1", "", "ct-nextcloud .11", "ct-web .12", "ct-servizos .13"], AZUL, AZUL_F),
        (1020, "VLAN 20 · Xestión", ["10.10.20.0/24", "pasarela .1", "", "ct-zabbix .11"], VERDE, VERDE_F),
        (1510, "VLAN 30 · IaaS", ["10.10.30.0/24", "pasarela .1", "", "servidores dos clientes", ".100 a .199"], MORADO, MORADO_F),
    ]
    for x, tit, liñas, cor, fondo in redes:
        c.liña((1000, 510, x + 225, 640), cor=cor, grosor=3)
        c.caixa(x, 640, x + 450, 940, tit, liñas, cor, fondo)
    c.d.text((40, 985), "Regras principais do cortalumes:", font=fonte(24, True), fill=AZUL)
    c.nota(1025, ["  · Administración chega a todo; desde fóra só se publica o HTTPS de WordPress (un porto).",
                  "  · Servizos: saída a Internet; non poden entrar na VLAN do IaaS.",
                  "  · Xestión: Zabbix chega aos axentes de todos os servidores.",
                  "  · IaaS: só Internet e o DNS de CastroCloud; illada das demais redes."], tam=22)
    c.gardar("diagrama-rede-loxica.png")


def servizos():
    c = Lenzo(2000, 1000, "Arquitectura de servizos: contedores LXC con Docker dentro")
    ct = [
        ("ct-nextcloud", "pve1 · VLAN 10", ["Nginx (web)", "Nextcloud (PHP-FPM)", "cron de Nextcloud", "MySQL 8.4"]),
        ("ct-web", "pve3 · VLAN 10", ["Nginx (HTTP e HTTPS)", "WordPress (PHP-FPM)", "MySQL 8.4", "WP-CLI (a demanda)"]),
        ("ct-servizos", "pve3 · VLAN 10", ["lldap (usuarios e grupos)", "Bind9 (DNS castrocloud.lan)"]),
        ("ct-zabbix", "pve2 · VLAN 20", ["servidor de Zabbix", "web de Zabbix (Nginx)", "MySQL 8.4", "informe diario (Python)"]),
    ]
    for i, (nome, onde, docker) in enumerate(ct):
        x = 40 + i * 490
        c.caixa(x, 90, x + 450, 640, nome, [], AZUL, GRIS_F, tam_tit=30)
        c.d.text((x + 16, 145), onde, font=fonte(21), fill=GRIS)
        c.d.text((x + 16, 185), "Debian 13 · Docker Compose", font=fonte(21), fill=GRIS)
        for j, s in enumerate(docker):
            y = 225 + j * 80
            c.caixa(x + 20, y, x + 430, y + 65, s, [], VERDE, VERDE_F, tam_tit=21)
        c.caixa(x + 20, 560, x + 430, 620, "axente Zabbix 2", [], GRIS, "white", tam_tit=19)
    c.liña((265, 640, 265, 690, 1245, 690), cor=MORADO, grosor=3)
    c.frecha(1245, 690, 640, MORADO)
    c.d.text((300, 703), "Nextcloud autentica as persoas usuarias en lldap (LDAP, porto 3890)", font=fonte(22), fill=MORADO)
    c.frecha(1735, 740, 640, VERDE)
    c.d.text((1300, 748), "Zabbix recibe os datos de todos os axentes", font=fonte(22), fill=VERDE)
    c.nota(812, ["Todo o software desprega Ansible (roles comun, servizos, nextcloud, wordpress, zabbix, copias_mysql e informe);",
                 "Terraform crea os contedores, o almacenamento Ceph, a alta dispoñibilidade e as copias.",
                 "Os datos de cada servizo van en volumes de Docker dentro do disco do seu contedor, en Ceph (tres copias).",
                 "Ás 01:30, copia-mysql.sh exporta as bases de datos; ás 02:00, o PBS copia todos os contedores."])
    c.gardar("diagrama-servizos.png")


if __name__ == "__main__":
    SAIDA.mkdir(parents=True, exist_ok=True)
    rede_fisica()
    rede_loxica()
    servizos()
    print("Figuras gardadas en", SAIDA)
