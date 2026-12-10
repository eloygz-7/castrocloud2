# CastroCloud · Guion do vídeo de seguimento (para o profesor)

Resumo do estado e de como está montado. **4-5 minutos**, unha voz, en
directo sobre o clúster.

**Antes:** clúster acendido e san; abertos a web de Proxmox, VS Code co
repositorio, unha terminal en ct-nextcloud e Nextcloud co usuario `persoa1`.
Que non saian contrasinais, o CSV de `altas/`, os `.env` nin a IP pública.

## 1. O clúster (0:00-0:45) · web de Proxmox

> CastroCloud corre en tres nodos de Proxmox VE en clúster, con Ceph: os
> discos dos servidores están replicados nos tres, e a alta dispoñibilidade
> pode arrancar cada servidor en calquera nodo. A rede vai en VLANs detrás
> dunha devasa OPNsense.

- Ensinar os tres nodos en verde e os catro contedores máis OPNsense.

## 2. Os contedores (0:45-2:00) · web de Proxmox e terminal

> Cada servizo é un contedor LXC con Debian 13, sen privilexios, e dentro os
> programas van en Docker Compose.

- ct-nextcloud: Nextcloud e MySQL · ct-web: WordPress e MySQL ·
  ct-servizos: lldap (usuarios) e Bind9 (DNS) · ct-zabbix: Zabbix e MySQL.
- Terminal en ct-nextcloud: `cd /opt/castrocloud/nextcloud && docker compose ps`
  → catro servizos: base de datos, Nextcloud, Nginx e cron.

> LXC gasta moita menos memoria ca unha máquina virtual, e Docker separa cada
> programa con versións fixas.

## 3. O despregamento (2:00-3:15) · VS Code

> Todo está no repositorio, en tres pasos:

1. **Terraform** crea en Proxmox os contedores, as VLANs, OPNsense, a alta
   dispoñibilidade e as copias. Ensinar `terraform/variables.tf`: unha liña
   por contedor (nodo, IP, VLAN, RAM e disco).
2. **Ansible** entra en cada contedor, instala Docker, pon o `compose.yml` de
   cada servizo, xera os contrasinais e arráncao. Ensinar `ansible/sitio.yml`.
3. **Scripts de Bash** para o día a día, como dar de alta un cliente.

## 4. Funcionando (3:15-4:15) · Nextcloud e Zabbix

- Nextcloud con `persoa1`, un usuario do LDAP creado con `alta-cliente.sh`,
  e a carpeta común do seu despacho.
- Zabbix: os catro servidores en verde.

## 5. Peche (4:15-4:45)

> Os servizos, as VLANs, Ceph, a alta dispoñibilidade e as copias funcionan.
> Falta ampliar os discos de copias de pve2, a IP flotante da web e o vídeo
> final.
