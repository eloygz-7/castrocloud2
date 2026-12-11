# CastroCloud · Guion do vídeo de seguimento (para o profesor)

Resumo do estado e de como está montado. **4-5 minutos**, unha voz, en
directo sobre o clúster.

**Antes:** clúster acendido e san; abertos a web de Proxmox, VS Code co
repositorio, unha terminal en ct-nextcloud, LAM e Nextcloud co usuario
`persoa1`. Que non saian contrasinais, `terraform.tfvars`, a carpeta `vpn/`
nin a IP pública.

## 1. O clúster (0:00-0:45) · web de Proxmox

> CastroCloud corre en tres nodos de Proxmox VE en clúster, con Ceph: os
> discos dos servidores están replicados nos tres, e a alta dispoñibilidade
> pode arrancar cada servidor en calquera nodo. A rede vai en VLANs detrás
> dunha devasa OPNsense.

- Ensinar os tres nodos en verde e os catro contedores máis OPNsense.

## 2. Os contedores (0:45-2:00) · web de Proxmox e terminal

> Cada servizo é un contedor LXC con Debian 13, sen privilexios, e dentro os
> programas son paquetes de Debian, sen Docker.

- ct-nextcloud: Nginx, PHP e MariaDB para Nextcloud · ct-web: o mesmo para
  WordPress · ct-servizos: OpenLDAP e LDAP Account Manager (usuarios) e Bind9
  (DNS) · ct-zabbix: Zabbix 7.0, Nginx, PHP e MariaDB.
- Terminal en ct-nextcloud: `systemctl status nginx php8.4-fpm mariadb --no-pager`
  → os tres servizos activos.

> LXC gasta moita menos memoria ca unha máquina virtual, e os paquetes de
> Debian actualízanse co sistema.

## 3. O despregamento (2:00-3:15) · VS Code

> Proxmox, Terraform, Ansible e os servizos, en tres pasos:

1. **Terraform** crea en Proxmox os contedores, as VLANs, OPNsense, a alta
   dispoñibilidade e as copias. Ensinar `terraform/variables.tf`: unha liña
   por contedor (nodo, IP, VLAN, RAM e disco).
2. **Ansible** só instala con apt os paquetes de cada contedor, sen
   configuralos. Ensinar `ansible/host_vars/ct-servizos.yml`: a lista de
   paquetes.
3. **A configuración dos servizos** faina Yara a man, entrando pola VPN e
   seguindo a guía (`documentos/Guía de configuración dos servizos.md`).

## 4. Funcionando (3:15-4:15) · LAM, Nextcloud e Zabbix

Se Yara aínda non rematou a guía, ensinar o que xa estea configurado e, do
resto, a páxina de fábrica (p. ex. a de benvida de Nginx en `http://10.10.10.11`).

- LAM: o usuario `persoa1` no grupo `cliente-despacho-demo`.
- Nextcloud: entrar con `persoa1` e o seu contrasinal do LDAP.
- Zabbix: os catro servidores en verde.

## 5. Peche (4:15-4:45)

> Ceph, a alta dispoñibilidade, as copias e o despregamento sen Docker
> funcionan, e os servizos configúranse coa guía. Falta ampliar os discos de
> copias de pve2, a IP flotante da web e o vídeo final.
