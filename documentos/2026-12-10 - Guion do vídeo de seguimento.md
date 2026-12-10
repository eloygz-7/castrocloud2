# CastroCloud · Guion do vídeo de seguimento (para o profesor)

Non é o vídeo final: é para ensinar o estado dos servizos e explicar como está
montado, sobre todo os contedores e o despregamento. Duración orientativa:
**10-12 minutos**, unha soa voz. Grávase en directo sobre o clúster, sen
diapositivas.

## Antes de gravar

- Clúster acendido e san (`ceph -s` en HEALTH_OK, `pvecm status` con 3 votos,
  `ha-manager status` con todo «started»).
- Abertos de antemán: a web de Proxmox (pve1), VS Code co repositorio, unha
  terminal con SSH a pve1 e as webs de Nextcloud, WordPress e Zabbix. Zoom ao
  125-150 %.
- Crear antes un cliente de proba (`./scripts/alta-cliente.sh despacho-demo
  basico persoa1`) e entrar unha vez con el en Nextcloud.
- **Non poden saír na pantalla:** contrasinais, o CSV de `altas/`,
  `ansible/segredos/`, `terraform.tfvars`, os `.env` dos servizos, a IP pública
  nin o router. Ollo con `cat .env` ou `docker compose config`, que mostran os
  contrasinais.

## 1. Onde está todo (0:00-1:30)

**Pantalla:** web de Proxmox, vista do centro de datos.

> Este é o estado actual de CastroCloud. Hai tres nodos de Proxmox VE 9.2 en
> clúster, como máquinas virtuais de VirtualBox en dous ordenadores: pve1 e
> pve3 no meu equipo con Linux e pve2 noutro PC con Windows. Os tres teñen
> virtualización anidada e un cable Ethernet directo entre os dous equipos.

- Ensinar os tres nodos en verde e, debaixo de cada un, o que leva:
  pve1 → ct-nextcloud e OPNsense (MV 200); pve3 → ct-web e ct-servizos;
  pve2 → ct-zabbix.
- Terminal en pve1: `pvecm status` (3 votos) e `ceph -s` (HEALTH_OK, 3 OSD).

## 2. Como son os contedores (1:30-4:00)

> Cada servizo vai nun contedor LXC de Proxmox, non nunha máquina virtual:
> gastan moita menos memoria, que é o que máis falta nos equipos de proba. E
> dentro de cada contedor os programas van en Docker Compose.

**Pantalla:** web de Proxmox → ct-nextcloud → Resumo, Recursos e Rede.

- Os catro contedores, con Debian 13:

  | Contedor | ID | IP (VLAN) | RAM | Disco | Dentro, en Docker |
  |---|---|---|---|---|---|
  | ct-nextcloud | 211 | 10.10.10.11 (10) | 1,5 GB | 10 GB | Nginx, Nextcloud (PHP-FPM), cron e MySQL |
  | ct-web | 212 | 10.10.10.12 (10) | 512 MB | 8 GB | Nginx (HTTP e HTTPS), WordPress e MySQL |
  | ct-servizos | 213 | 10.10.10.13 (10) | 512 MB | 3 GB | lldap (directorio de usuarios) e Bind9 (DNS) |
  | ct-zabbix | 214 | 10.10.20.11 (20) | 1 GB | 6 GB | Zabbix server, a súa web e MySQL |

- Por que LXC con Docker dentro:
  - **Contedores sen privilexios** (`unprivileged`): o root do contedor non é
    root no nodo. Para que funcione Docker dentro só fai falta activar
    `nesting`.
  - **Disco en Ceph** (`ceph-datos`): o disco do contedor está replicado nos
    tres nodos, e por iso a alta dispoñibilidade pode arrancalo en calquera.
  - **Rede:** cada contedor vai na ponte `vmbr1` coa etiqueta da súa VLAN e
    sae por OPNsense (pasarela `.1` da VLAN).
  - **Docker Compose** separa cada programa (web, aplicación, base de datos),
    con versións fixas das imaxes, e permite actualizar un sen tocar o resto.

**Pantalla:** terminal.

```bash
ssh root@10.10.10.11
cd /opt/castrocloud/nextcloud
ls                        # compose.yml e nginx.conf (o .env está oculto: NON abrilo)
docker compose ps         # os catro servizos «running»
```

- Abrir `compose.yml` e explicar os servizos: `db` (MySQL), `app` (Nextcloud),
  `web` (Nginx, porto 80) e `cron`; os volumes gardan os datos; os
  contrasinais veñen do `.env`, que crea Ansible e só le root.
- O mesmo patrón en todos: `/opt/castrocloud/<servizo>/` cun `compose.yml`.

## 3. Como se despregou (4:00-7:00)

> Nada está feito a man nos servidores: hai tres pasos e todo está no
> repositorio.

**Pantalla:** VS Code co repositorio (`terraform/`, `ansible/` e `scripts/`).

1. **Nodos e clúster:** `scripts/crear-nodo-proxmox.sh` crea cada máquina en
   VirtualBox; logo instálase Proxmox desde a ISO e únense en clúster.
   `configurar-ceph.sh` instala Ceph en cada nodo (monitor, xestor e un disco
   OSD por nodo) e crea o pool `ceph-datos`.
2. **Terraform crea a infraestrutura** a través da API de Proxmox:
   - Ensinar `terraform/variables.tf`, a variable `contedores`: unha liña por
     servidor co nodo, o ID, a VLAN, a IP, a RAM, o disco e os núcleos.
   - Ensinar `main.tf`: un só recurso crea os catro contedores a partir desa
     táboa (`for_each`), coa plantilla de Debian, `unprivileged`, `nesting`, o
     disco en Ceph e a VLAN.
   - Terraform tamén crea as pontes e VLANs (`rede.tf`), a MV de OPNsense
     (`opnsense.tf`), a alta dispoñibilidade (`alta-disponibilidade.tf`) e as
     copias (`copias.tf`).
   - Ao final xera o inventario de Ansible (`outputs.tf` →
     `ansible/inventario.ini`).
   - Terminal: `terraform plan` → «No changes»: o que hai en Proxmox coincide
     co código.
3. **Ansible configura o de dentro:**
   - Ensinar `ansible/sitio.yml`: un play por servidor.
   - Rol `comun` (todos): instala Docker e o axente de Zabbix.
   - Un rol por servizo (`nextcloud`, `wordpress`, `servizos`, `zabbix`):
     copia o `compose.yml`, xera os contrasinais (gárdanse en
     `ansible/segredos/`, fóra de git), arranca Docker Compose e remata a
     configuración (Nextcloud co LDAP de lldap, WordPress en galego con
     WP-CLI, Zabbix pola súa API).
   - Se se executa outra vez, non cambia nada: é idempotente.
4. **Scripts de Bash** para o día a día: `alta-cliente.sh`,
   `crear-servidor-iaas.sh`, `probar-restauracion.sh`, `copia-mysql.sh`…

## 4. Os servizos funcionando (7:00-9:30)

- **Nextcloud** (10.10.10.11): entrar co usuario do cliente de proba (vén do
  LDAP) e ensinar a carpeta común do despacho.
- **Alta dun cliente:** `./scripts/alta-cliente.sh despacho-demo2 basico
  persoa2` (ensinar só a saída): crea o grupo e a persoa en lldap e, en
  Nextcloud, a cota e a carpeta común.
- **WordPress** (10.10.10.12): a web e a entrada do Gantt no blog. Desde fóra
  publícase un só porto, que pasa por OPNsense ata ct-web.
- **lldap e DNS** (10.10.10.13): o directorio de usuarios e `dig
  nextcloud.castrocloud.lan @10.10.10.13`.
- **Zabbix** (10.10.20.11): os catro servidores en verde e un gráfico.
- **OPNsense:** as tres VLANs (servizos, xestión e IaaS) e as súas regras.

## 5. Alta dispoñibilidade (9:30-10:30)

- `ha-manager crm-command node-maintenance enable pve2` e ensinar como
  ct-zabbix pasa a outro nodo (uns 45 segundos); despois `... disable pve2`
  e volve.

## 6. Estado e o que falta (10:30-11:30)

> Para rematar, o estado real:

- **Feito:** os catro servizos, OPNsense coas VLANs, Ceph, alta
  dispoñibilidade, monitorización e a web publicada.
- **Corrixido esta semana:** Zabbix tiña as IPs antigas da wifi e a
  sincronización das copias fallaba por un permiso; e a copia diaria non se
  facía porque o clúster está apagado ás 02:00. Agora faise ao arrancar. Todo
  está no rexistro de incidencias.
- **Falta:**
  - ampliar os discos de copias de pve2;
  - aplicar a IP flotante con keepalived, para que a web siga accesible se
    OPNsense cambia de nodo;
  - e o vídeo final e a exposición.

## Despois de gravar

- Ver o vídeo enteiro buscando contrasinais, IPs públicas ou correos.
- Apagar o clúster como sempre: `ceph osd set noout` e os tres nodos á vez.
