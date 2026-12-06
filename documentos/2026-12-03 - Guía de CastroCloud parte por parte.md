# Guía de CastroCloud parte por parte

Qué es cada pieza del proyecto, cómo funciona por dentro, en qué ficheros está
y **qué hay que tocar para cambiarla**. Complementa a
`2026-12-03 - Cómo funciona CastroCloud con Ceph.md`, que da la visión general.

Índice:

0. [El mapa: capas y estado actual](#0-el-mapa-capas-y-estado-actual)
1. [Los equipos y VirtualBox](#1-los-equipos-y-virtualbox)
2. [Proxmox y el clúster](#2-proxmox-y-el-clúster)
3. [Las redes](#3-las-redes)
4. [OPNsense](#4-opnsense)
5. [El almacenamiento: Ceph, ZFS y local](#5-el-almacenamiento-ceph-zfs-y-local)
6. [Terraform: cómo funciona](#6-terraform-cómo-funciona)
7. [Los contenedores LXC](#7-los-contenedores-lxc)
8. [La alta disponibilidad](#8-la-alta-disponibilidad)
9. [Ansible: conexión y configuración](#9-ansible-conexión-y-configuración)
10. [Los servicios uno a uno](#10-los-servicios-uno-a-uno)
11. [Las copias de seguridad](#11-las-copias-de-seguridad)
12. [Los scripts de operación diaria](#12-los-scripts-de-operación-diaria)
13. [Los secretos: dónde vive cada uno](#13-los-secretos-dónde-vive-cada-uno)
14. [Recetas: «quiero cambiar X»](#14-recetas-quiero-cambiar-x)
15. [Lo que falta y correcciones](#15-lo-que-falta-y-correcciones)

---

## 0. El mapa: capas y estado actual

Todo el proyecto son capas, una dentro de otra. Cada capa la monta una
herramienta distinta:

```
Capa                          Qué es                                 Quién la monta
────────────────────────────  ─────────────────────────────────────  ───────────────────────────────
1. Equipos físicos            PC Linux de Eloy + PC con Windows      (hardware)
2. Máquinas de VirtualBox     pve1, pve3 (Linux) · pve2 (Windows)    scripts crear-nodo-proxmox,
                              tarjetas de red y discos                preparar-disco-externo,
                                                                     preparar-ceph-virtualbox
3. Proxmox VE + clúster       instalado a mano desde la ISO          a mano (instalador)
4. Redes y almacenamiento     vmbr1/2/3, ZFS, Ceph                   Terraform + scripts en los nodos
   de cada nodo                                                      (configurar-nat, configurar-ceph)
5. Servidores                 4 LXC + VM OPNsense + HA + copias      Terraform
6. Dentro de cada servidor    Docker, apps, usuarios, DNS...         Ansible
7. Operación diaria           altas de clientes, IaaS, web           scripts (alta-cliente...)
```

La regla de oro para saber qué tocar: **¿en qué capa está lo que quieres
cambiar?** Si es «cuánta RAM tiene un servidor», capa 5 → Terraform. Si es
«qué versión de Nextcloud», capa 6 → Ansible. Si es «otro disco en la MV»,
capa 2 → scripts de VirtualBox.

### Estado actual (importante)

Desde el 2026-12-03 el clúster está **al día con el código**:

| Cambio | En el clúster real |
|---|---|
| **Ceph** | Aplicado: 3 mon, 3 OSD, los 4 contenedores y OPNsense con disco en `ceph-datos`, sin replicación ZFS. Los discos de Ceph de pve1 y pve3 están en el NVMe; el de pve2 tiene 40 GB |
| **VLANs con OPNsense** | Aplicado: los servidores están en 10.10.10.x y 10.10.20.x; las IPs de la wifi (192.168.0.231-234) ya no existen |
| **pve2 como nodo completo** (2026-12-06) | Aplicado: pve2 en un PC nuevo con Windows (8 GB, 4 núcleos, virtualización anidada), lleva ct-zabbix; la troncal va por el cable y a pve2 le llega por un túnel VXLAN desde pve1 |
| **Web desde fuera** (2026-12-06) | Aplicado: router → pve1:8443 → OPNsense (Destination NAT) → ct-web:443 |

Lo que falta está en el apartado 15 y en `CAMBIOS-PENDENTES.md`. Las
incidencias y cómo se resolvieron están en `documentos/Incidencias.md`.

---

## 1. Los equipos y VirtualBox

### Qué es

Proxmox está pensado para instalarse en servidores físicos. Aquí no hay
servidores, así que cada nodo de Proxmox es **una máquina virtual de
VirtualBox**. Proxmox no sabe que es virtual: ve sus tarjetas de red y sus
discos como si fueran reales.

| MV | Equipo | RAM / CPU por defecto | Notas |
|---|---|---|---|
| pve1 | Linux de Eloy | 8 GB / 4 | Virtualización anidada **on** (puede llevar la VM de OPNsense) |
| pve3 | Linux de Eloy | 8 GB / 4 | Igual que pve1 |
| pve2 | Windows (PC nuevo, 16 GB) | 8 GB / 4 | Virtualización anidada **on** (hubo que quitar la seguridad basada en virtualización, VBS, de Windows). Lleva ct-zabbix, su copia de Ceph y el PBS secundario |

### Cómo es una MV por dentro

**Tarjetas de red** (dentro de Proxmox se llaman `enp0sN`):

| Adaptador VirtualBox | Dentro de Proxmox | Modo | Para qué |
|---|---|---|---|
| 1 | `enp0s3` → `vmbr0` | Puente sobre la wifi | Acceso a los nodos (192.168.0.21x), web de Proxmox, Internet |
| 2 | `enp0s8` → `vmbr1` | Puente sobre el **cable** Ethernet, modo promiscuo | Troncal de VLANs y red de administración (`troncal-polo-cable.sh`). En pve2 no se usa: le llega por el túnel VXLAN (apartado 3) |
| 3 | `enp0s9` → `vmbr3` | Puente sobre el **cable** Ethernet | Red de Ceph (10.30.0.0/24) |

**Discos** (controladora SATA; el puerto decide el nombre dentro):

| Puerto SATA | Dentro de Proxmox | Para qué |
|---|---|---|
| 0 | `/dev/sda` | Sistema (Proxmox) |
| 1 | DVD | ISO del instalador (se vacía después) |
| 2 | `/dev/sdb` | Pool ZFS `datos` (ahora libre, para pruebas) |
| 3, 4, 5 | `/dev/sdc`, `sdd`, `sde` | Las copias del PBS en RAID-Z1 |
| 6 | `/dev/sdf` | El OSD de Ceph |

> Por eso los scripts usan `/dev/sdb`, `sdc-sde` y `sdf` a ciegas: el puerto
> SATA fija el nombre. **Si cambias un disco de puerto, cambia su nombre** y hay
> que cambiar la variable que lo usa (`disco_zfs`, `DISCOS` de
> `configurar-pbs.sh`, `DISCO` de `configurar-ceph.sh`).

### Los scripts de esta capa

| Script | Dónde | Qué hace |
|---|---|---|
| `crear-nodo-proxmox.sh` | Linux | Crea la MV: RAM, CPU, adaptador 1, disco de sistema, DVD con la ISO (la descarga y comprueba su SHA-256). Opcionales: `DATOS_GB` (sdb), `COPIAS_GB` (sdc-sde) |
| `crear-nodo-proxmox.ps1` | Windows | Lo mismo para pve2, en PowerShell (`-Adaptador "Wi-Fi"`) |
| `preparar-disco-externo.sh` | Linux | Formatea un disco USB, lo monta en `/mnt/castrocloud` y crea allí los discos de pve1/pve3 (sdb-sde), porque el disco interno se queda corto |
| `preparar-ceph-virtualbox.sh` / `.ps1` | Linux / Windows | Añade el adaptador 3 (cable) y el disco de Ceph en el puerto 6 |
| `preparar-pve2-completo.ps1` | Windows | pve2 a 8 GB y 4 núcleos, virtualización anidada y adaptador 2 en el cable |
| `troncal-polo-cable.sh` | Linux | Pasa el adaptador 2 de pve1 y pve3 al cable y da al PC la IP 192.168.56.1 en él, con la ruta a las VLANs (perfil de NetworkManager, se mantiene al reiniciar) |
| `rede-laboratorio.sh` | Linux | **Plan B**, no se usa: si la wifi del instituto aísla los equipos, monta una red propia 10.20.0.0/24 por cable |

Todos piden la MV **apagada**: VirtualBox no deja cambiar controladoras en
marcha, y las tarjetas cambiadas en caliente pueden quedarse sin pasar
tráfico (pasó el 2026-12-06).

Para la virtualización anidada en Windows no basta `bcdedit /set
hypervisorlaunchtype off`: también hay que quitar VBS (comprobar que
`VirtualizationBasedSecurityStatus` da `0`; ver `documentos/Incidencias.md`).

### Qué cambiar y dónde

| Quiero… | Toco… |
|---|---|
| Más RAM o CPU a un nodo | Con la MV apagada: `VBoxManage modifyvm pve1 --memory 10240 --cpus 4` (los scripts solo sirven al crear) |
| Usar otra tarjeta del PC para la wifi o el cable | `IFACE=` en el `.sh`, `-Adaptador` en el `.ps1`, `IFACE_CEPH=` en `preparar-ceph-virtualbox.sh` |
| Un disco más grande | `ZFS_GB`, `PBS_GB`, `CEPH_GB` al crearlo (los discos son dinámicos: ocupan lo usado) |

---

## 2. Proxmox y el clúster

### Qué es

**Proxmox VE** es el hipervisor (tipo 1, requisito del profesor). Gestiona dos
tipos de invitados:

- **LXC**: contenedores que comparten el núcleo de Linux del nodo. Ligeros,
  arrancan en segundos y no necesitan virtualización anidada. Aquí: los 4
  servidores de los servicios.
- **VM (KVM)**: máquinas virtuales completas con su propio sistema. Aquí:
  OPNsense (es FreeBSD, no puede ser LXC) y los servidores IaaS de clientes.

Los tres nodos forman un **clúster**:

- **Configuración compartida**: `/etc/pve` es igual en los tres. Por eso
  Terraform habla con uno solo (pve1, `proxmox_endpoint`) y crea cosas en
  cualquiera con `node_name`.
- **Quórum**: el clúster solo toma decisiones si hay mayoría (2 de 3). Si
  quedan dos nodos, sigue funcionando; si queda uno, se bloquea para no
  hacer tonterías (por ejemplo, arrancar dos veces el mismo servidor). Por
  eso, para apagarlo todo, se apagan los tres nodos casi a la vez: el último
  que queda solo lo reinicia el vigilante de la HA.

### Cómo se conecta Terraform

En `terraform/provider.tf`: URL de la API (`https://192.168.0.211:8006/`) y
un **token de API** (`terraform@pve!provider=...`) que está en
`terraform.tfvars`, fuera de git. `insecure = true` porque Proxmox usa un
certificado autofirmado.

### Qué cambiar y dónde

| Quiero… | Toco… |
|---|---|
| Que Terraform hable con otro nodo | `proxmox_endpoint` en `terraform.tfvars` |
| Que pve2 deje de llevar servicios | `pve2_servizos = false` en `terraform.tfvars` (sus contenedores vuelven a pve1/pve3) |
| Qué contenedores prefieren pve2 | `reparto_pve2` en `variables.tf` (ahora `ct-zabbix`) |

---

## 3. Las redes

### Qué es

Cada nodo tiene cuatro **puentes** (`vmbrN`): un puente es un switch virtual
dentro del nodo; los invitados se «enchufan» a él y él sale por una tarjeta.

```
                  ┌───────────────────────── nodo pve1 / pve3 ──────────────────────────┐
wifi de casa ─────┤ vmbr0  192.168.0.21x  acceso al nodo, web de Proxmox, Internet       │
                  │                                                                      │
cable Ethernet ───┤ vmbr1  troncal VLAN-aware (sin IP)                                   │
(PC de Eloy .1)   │   ├── sin etiqueta: administración 192.168.56.0/24 (OPNsense .2)     │
                  │   ├── VLAN 10 servizos 10.10.10.0/24 ── ct-nextcloud, ct-web, ct-servizos
                  │   ├── VLAN 20 xestion  10.10.20.0/24 ── ct-zabbix                     │
                  │   └── VLAN 30 iaas     10.10.30.0/24 ── servidores de clientes        │
                  │                                                                      │
   (interna) ─────┤ vmbr2  10.99.0.1/30  salida de OPNsense (WAN 10.99.0.2), el nodo NAT │
                  │                                                                      │
cable Ethernet ───┤ vmbr3  10.30.0.1x/24  red de Ceph                                     │
                  └──────────────────────────────────────────────────────────────────────┘
```

Por el **mismo cable** van, sin etiqueta, Ceph (10.30.0.0/24) y la
administración (192.168.56.0/24), y con etiqueta las VLANs 10, 20 y 30.

**pve2 y el túnel VXLAN.** pve2 tiene los mismos puentes, pero a su `vmbr1`
la troncal no llega por el cable: el controlador Realtek del PC con Windows
quita la etiqueta de VLAN a las tramas que recibe. Por eso va dentro de un
**túnel VXLAN** (`vxtroncal`, VNI 100) entre pve1 y pve2 sobre la red de
Ceph: cada trama, con su etiqueta, viaja dentro de un paquete UDP que
Windows no toca.

```
pve2 vmbr1 ── vxtroncal ══ túnel UDP 4789 por 10.30.0.0/24 ══ vxtroncal ── vmbr1 pve1 ── cable ── pve3, PC
```

Solo une pve1 y pve2 para que no haya bucles (pve3 llega a pve2 a través de
pve1). Consecuencia: **si cae pve1, pve2 se queda sin troncal** hasta que
vuelva. MTU 1500: lo que no cabe en el túnel se fragmenta.

### Cómo viaja un paquete

**Un servidor sale a Internet** (por ejemplo, `apt update` en ct-web):

```
ct-web 10.10.10.12 ──VLAN 10──► OPNsense 10.10.10.1 (cortafuegos, NAT a 10.99.0.2)
   ──vmbr2──► nodo 10.99.0.1 (NAT a su IP de la wifi, configurar-nat.sh)
   ──vmbr0──► router de casa ──► Internet
```

Hay **doble NAT** (OPNsense y el nodo). ¿Por qué el segundo? La wifi solo deja
pasar el tráfico con la MAC de la propia MV, no el de las máquinas que van
dentro. OPNsense no podría hablar con el router directamente; el nodo sí. En
un CPD con cable, la WAN de OPNsense iría directa al router.

**El PC de Eloy entra en un servidor** (Ansible, SSH, web):

```
PC 192.168.56.1 ──ruta 10.10.0.0/16 via 192.168.56.2──► OPNsense ──VLAN──► servidor
```

Esa ruta la pone el perfil de NetworkManager `castrocloud-troncal` que crea
`troncal-polo-cable.sh`, y se mantiene al reiniciar el PC.

**Los servidores entre sí**: ct-web y ct-nextcloud están en la misma VLAN y se
hablan directamente. ct-zabbix (VLAN 20) habla con los demás pasando por
OPNsense, que decide si lo deja.

### Ficheros

| Fichero | Qué define |
|---|---|
| `terraform/rede.tf` | `vmbr1` (troncal, `vlan_aware`; puertos `enp0s8` en pve1 y pve3, más `vxtroncal` en pve1 y solo `vxtroncal` en pve2) y `vmbr2` (10.99.0.1/30) en los tres |
| `terraform/ceph.tf` | `vmbr3` (10.30.0.1x/24, puerto `enp0s9`) en los tres nodos |
| `terraform/variables.tf` | `vlans`, `interface_troncal`, `tunel_troncal`, `saida_opnsense`, `ceph`, `dns`, `pve2_servizos`, `reparto_pve2` |
| `scripts/troncal-vxlan.sh` | Crea `vxtroncal` en `/etc/network/interfaces` de pve1 y pve2 (antes del `terraform apply`; la API de Proxmox solo acepta como puerto lo que ve en ese fichero) |
| `scripts/configurar-nat.sh` | Reenvío IPv4 + regla nft `masquerade` para 10.99.0.0/30 + servicio systemd para que dure tras reiniciar |
| `scripts/publicar-web.sh` | Abre **solo** WordPress a Internet: router (puerto público) → pve1:8443 → OPNsense 10.99.0.2:8443 (Destination NAT) → ct-web:443. Ejecutado en pve1 y pve3: solo funciona en el nodo donde esté OPNsense |

### Qué cambiar y dónde

| Quiero… | Toco… |
|---|---|
| Otra VLAN o cambiar un rango | `vlans` en `variables.tf` **y** OPNsense (interfaz, IP, reglas) **y** `redes_internas` en `ansible/group_vars/all.yml` (Bind solo responde a esas redes) |
| Pasar un servidor a otra VLAN | Su `vlan` e `ip` en `contedores` → `terraform apply` → regenerar inventario → `ansible-playbook sitio.yml` (el DNS y otros usan las IPs) |
| Cambiar los DNS que usan los contenedores | `dns` en `variables.tf` (al crearlos) y `dns_externos` en `group_vars` (los reenviadores de Bind) |
| Cerrar o abrir tráfico entre redes | Reglas de OPNsense (apartado 4), no Terraform |

---

## 4. OPNsense

### Qué es

El **cortafuegos y router** de las VLANs. Es una VM (ID 200) en pve1, con
disco en Ceph y HA (si cae pve1, arranca en pve3; puede porque `vmbr2` tiene
la misma IP en los dos nodos).

```
vtnet0 (WAN) ── vmbr2 ── 10.99.0.2/30, pasarela 10.99.0.1 (el nodo)
vtnet1 (LAN) ── vmbr1 ── sin etiqueta 192.168.56.2 · vlan01 10.10.10.1 · vlan02 10.10.20.1 · vlan03 10.10.30.1
```

### Quién hace qué

- **Terraform** (`opnsense.tf`) solo crea la **máquina**: descarga la ISO,
  crea la VM con dos tarjetas y la mete en HA. Mientras
  `opnsense_instalado = false`, deja puesto el DVD.
- **La instalación y la configuración son a mano**, en la consola y la web
  (`https://192.168.56.2`), siguiendo `opnsense/LEEME.md`: interfaces, VLANs,
  IPs y reglas. Terraform no sabe configurar OPNsense por dentro.
- La configuración final se descarga (System → Configuration → Backups) y se
  guarda en `ansible/segredos/opnsense-config.xml`, fuera de git porque lleva
  contraseñas.

### Las reglas (la primera que coincide gana)

| Desde | Puede ir a | No puede ir a |
|---|---|---|
| Administración (PC de Eloy) | Todo | — |
| VLAN 10 servizos | Internet y el resto de servizos | VLAN 30 (los clientes) |
| VLAN 20 xestion (Zabbix) | Todo (necesita llegar a los agentes) | — |
| VLAN 30 iaas (clientes) | Internet y el DNS 10.10.10.13:53 | Cualquier red interna |

### Qué cambiar y dónde

| Quiero… | Toco… |
|---|---|
| Una regla nueva | Web de OPNsense → Firewall → Rules; anotarla en `opnsense/LEEME.md` y descargar de nuevo el `config.xml` |
| Más RAM o disco para OPNsense | `opnsense` en `variables.tf` → `terraform apply` |
| Otra versión de la ISO | `opnsense_iso` (URL y SHA-256). Solo afecta a instalaciones nuevas |

---

## 5. El almacenamiento: Ceph, ZFS y local

### Los tres almacenamientos

| Nombre en Proxmox | Qué es | Dónde está | Para qué |
|---|---|---|---|
| `local` | Carpeta en el disco del sistema de cada nodo | Cada nodo, separado | Plantillas LXC, ISOs |
| `ceph-datos` | Pool de Ceph (RBD) | Repartido entre los tres nodos, 3 copias | **Los discos de todos los servidores** |
| `zfs-datos` | Pool ZFS `datos` en `/dev/sdb` | Cada nodo, separado | Libre: pruebas de restauración |
| `pbs-pveN` | Proxmox Backup Server | Cada nodo, RAID-Z1 en sdc-sde | Copias (apartado 11) |

### Ceph, en corto

- Cada nodo aporta un disco (`/dev/sdf`) como **OSD** (el proceso que guarda
  datos).
- Cada bloque de cada servidor se guarda **3 veces**, una en cada nodo
  (`size 3`). Se puede seguir escribiendo con 2 (`min_size 2`).
- Los **monitores** (uno por nodo) llevan el mapa de quién guarda qué, y
  necesitan mayoría, como el quórum. Los **gestores** (uno en cada nodo, uno
  activo) dan estadísticas.
- Todo el tráfico entre OSD va por la red de Ceph (`vmbr3`, el cable), no por
  la wifi.

Lo importante para la HA: **el disco no está en un nodo, está en todos**. Si
un nodo cae, otro arranca el servidor con el disco tal como estaba.

### Quién monta cada cosa

| Pieza | Quién |
|---|---|
| Red `vmbr3` | Terraform (`ceph.tf`) |
| Instalar Ceph, monitores, gestores, OSD, pool `ceph-datos` | `scripts/configurar-ceph.sh`, en cada nodo (pve1, pve3, pve2) |
| Usar `ceph-datos` en los discos | Terraform (`main.tf`, `opnsense.tf`, por nombre: `var.ceph.almacen`) |
| Pool ZFS `datos` | Terraform (`almacenamento.tf`). **No se borra de Terraform**: quitarlo destruiría el pool |

### Qué cambiar y dónde

| Quiero… | Toco… |
|---|---|
| Que los servidores vayan a otro almacenamiento | `ceph.almacen` en `variables.tf`. **Cuidado**: en un servidor ya creado, Terraform lo destruiría y lo crearía de nuevo. Para moverlos sin perder datos: `pct move-volume` / `qm disk move` primero y luego cambiar el código |
| Otro disco para el OSD | `DISCO=/dev/sdX` al lanzar `configurar-ceph.sh` |
| Menos memoria para cada OSD | `MEMORIA_OSD` en `configurar-ceph.sh` (1 GiB por defecto) |
| Ver cómo va Ceph | En un nodo: `ceph -s`, `ceph osd tree`, `pvesm status` |

---

## 6. Terraform: cómo funciona

### La idea

En vez de crear las cosas a mano en la web de Proxmox, se **describe** cómo
tienen que quedar en ficheros `.tf`. Terraform compara esa descripción con lo
que hay y hace solo lo que falta.

```
ficheros .tf  ──►  terraform plan  ──►  "voy a crear 2, cambiar 1, destruir 0"
(lo que quiero)    (compara con el         │
                   estado y la API)        ▼
                                     terraform apply  ──►  API de Proxmox
                                                            │
                                     terraform.tfstate ◄────┘  (apunta lo creado)
```

### Las piezas del lenguaje que usa el proyecto

| Pieza | Qué es | Ejemplo en el proyecto |
|---|---|---|
| `provider` | El «traductor» con la API de cada servicio | `bpg/proxmox` (Proxmox), `hashicorp/random` (contraseñas) |
| `variable` | Un valor configurable con un valor por defecto | `contedores`, `vlans`, `ceph`… en `variables.tf` |
| `terraform.tfvars` | Donde se cambian las variables sin tocar el código; aquí van los secretos | El token de la API, los datos del PBS. **Fuera de git** |
| `resource` | Una cosa que Terraform crea y gestiona | `proxmox_virtual_environment_container.servizo` |
| `for_each` | Crea un recurso por cada elemento de una lista o mapa | Un contenedor por cada entrada de `contedores`; un puente por nodo |
| `locals` | Valores calculados dentro del código | `local.nodos` (los 3), `local.servizos` (pve1, pve3) en `almacenamento.tf` |
| Referencias | Un recurso usa otro → Terraform los ordena solo | El contenedor usa `proxmox_network_linux_bridge.troncal[...]` → primero crea el puente |
| `depends_on` | Orden explícito cuando no hay referencia | `zfs-datos` espera al pool ZFS |
| `lifecycle { ignore_changes }` | Campos que Terraform no debe «corregir» | `node_name`: si la HA mueve un servidor, Terraform no lo devuelve |
| `count = cond ? 1 : 0` | Crear o no un recurso según una condición | La copia diaria solo existe si el PBS principal está configurado |
| `output` | Valores que Terraform enseña después | `inventario_ansible`, `contrasinal_root` |

### El estado (`terraform.tfstate`)

Es la memoria de Terraform: qué creó y con qué ID. Sin él, Terraform
intentaría crearlo todo otra vez. Está en el PC de Eloy y **no va a git**
porque contiene la contraseña de root de los contenedores. Si se pierde, hay
que volver a importar los recursos (`terraform import`).

### Las tres palabras que más importan en un `plan`

| Ves | Significa | ¿Peligroso? |
|---|---|---|
| `~ update in-place` | Cambia algo sin recrear (descripción, RAM…) | No |
| `+ create` | Algo nuevo | No |
| `-/+ must be replaced` o `- destroy` | **Borra y crea de nuevo**. En un contenedor = se pierden sus datos | **Sí: no aplicar sin entender por qué** |

Cosas que fuerzan reemplazo en un contenedor: cambiar la plantilla, el
`vm_id`, a veces el almacenamiento del disco. Cambiar RAM, CPU o tamaño de
disco (hacia arriba) no.

### Órdenes útiles

```bash
terraform plan                                  # qué haría (sin tocar nada)
terraform apply                                 # hacerlo (pregunta antes)
terraform apply -target=proxmox_network_linux_bridge.ceph   # solo un recurso
terraform plan -refresh=false -target=...       # si pve2 está apagado
terraform output -raw contrasinal_root          # ver un output secreto
terraform state list                            # qué recursos conoce
terraform state rm RECURSO                      # olvidar un recurso sin borrarlo
```

### Los ficheros, uno a uno

| Fichero | Qué crea | Variables que lo controlan |
|---|---|---|
| `versions.tf` | Versiones de Terraform y de los providers | — |
| `provider.tf` | Conexión con la API | `proxmox_endpoint`, `proxmox_api_token` |
| `variables.tf` | Todas las variables | — |
| `almacenamento.tf` | `locals`, pool ZFS y `zfs-datos` | `disco_zfs`, `nodos_servizos` |
| `ceph.tf` | `vmbr3` en los 3 nodos | `ceph` |
| `rede.tf` | `vmbr1` y `vmbr2` en los nodos de servicios (con el túnel a pve2) | `interface_troncal`, `tunel_troncal`, `saida_opnsense` |
| `main.tf` | Plantilla Debian, contraseña root, los 4 contenedores | `contedores`, `vlans`, `dns`, `plantilla_lxc`, `ssh_clave_publica` |
| `opnsense.tf` | ISO, VM 200, su recurso de HA | `opnsense`, `opnsense_iso`, `opnsense_instalado` |
| `alta-disponibilidade.tf` | Recursos de HA y reglas de preferencia | `contedores`, `opnsense` |
| `copias.tf` | Los PBS como almacenamiento y la copia diaria | `pbs`, `pbs_segredos`, `pbs_principal`, `copia_hora`… |
| `outputs.tf` | Inventario de Ansible y contraseña root | `contedores` |

### En qué orden crea las cosas

Terraform lo deduce de las referencias:

```
plantilla Debian ──┐
puente vmbr1 ──────┼──► contenedores ──► recursos de HA ──► reglas de preferencia
contraseña root ───┘                         ▲
ISO OPNsense ──► VM OPNsense ──► HA OPNsense ┘
puentes vmbr2 ─────────┘
PBS (almacenamiento) ──► copia diaria
pool ZFS ──► zfs-datos          vmbr3 (Ceph): sin dependencias
```

---

## 7. Los contenedores LXC

### Qué es

Los cuatro servidores de los servicios. Todos salen del mismo recurso
(`main.tf`) y de la misma tabla (`contedores` en `variables.tf`):

| Nombre | ID | Nodo preferido | VLAN | IP | RAM | Disco | CPU | Lleva |
|---|---|---|---|---|---|---|---|---|
| ct-nextcloud | 211 | pve1 | servizos | 10.10.10.11 | 1536 MB | 10 GB | 2 | Nextcloud + MySQL + Nginx |
| ct-web | 212 | pve3 | servizos | 10.10.10.12 | 512 MB | 8 GB | 1 | WordPress + MySQL + Nginx |
| ct-servizos | 213 | pve3 | servizos | 10.10.10.13 | 512 MB | 3 GB | 1 | lldap + Bind9 |
| ct-zabbix | 214 | pve3 | xestion | 10.10.20.11 | 1024 MB | 6 GB | 1 | Zabbix + MySQL |

### Qué le pone Terraform a cada uno

- **Sin privilegios** (`unprivileged = true`): root dentro del contenedor no
  es root en el nodo. Más seguro.
- **`nesting = true`**: permite Docker dentro del LXC. (`keyctl` no se usa: solo
  root@pam puede activarlo, no un token.)
- **Disco en Ceph**, **red en `vmbr1` con la etiqueta de su VLAN**, pasarela
  la `.1` de la VLAN (OPNsense).
- **Plantilla Debian 13** descargada en cada nodo (el almacenamiento `local` no
  es compartido) y comprobada con SHA-512.
- **Contraseña root aleatoria** (solo para emergencias por consola) y **la clave
  SSH pública** del PC de Eloy (para Ansible).
- **Arranque con el nodo** (`start_on_boot`).

Un contenedor recién creado por Terraform está **vacío**: Debian, red y SSH.
Lo demás lo pone Ansible (apartado 9).

### Qué cambiar y dónde

| Quiero… | Toco… | Efecto |
|---|---|---|
| Más RAM o CPU | `ram` / `nucleos` en `contedores` | `apply` en el sitio, sin recrear |
| Más disco | `disco` (solo hacia arriba) | En el sitio |
| Un servidor nuevo | Una línea más en `contedores` + un play en `sitio.yml` + un rol | Se crea, entra solo en el inventario y en la HA |
| Cambiar su nodo preferido | `nodo` | Cambia la regla de HA; el contenedor no se recrea (`ignore_changes`) |
| Cambiar su IP | `ip` (y `vlan` si cambia de red) | En el sitio, pero luego hay que regenerar el inventario y pasar Ansible |
| Cambiar el `vm_id` | **No**: lo recrea (pierde los datos) | — |

---

## 8. La alta disponibilidad

### Qué es

Si un nodo cae, Proxmox arranca sus servidores en otro nodo, sin que nadie
haga nada, en uno o dos minutos.

### Cómo está montada (`alta-disponibilidade.tf` y `opnsense.tf`)

1. **Recurso de HA** por servidor (`ct:211`… y `vm:200`): Proxmox vigila que
   esté `started`. Si falla, lo reinicia una vez (`max_restart 1`); si sigue
   fallando, lo mueve una vez (`max_relocate 1`).
2. **Regla de preferencia** por nodo (`preferir-pve1`, `preferir-pve2`,
   `preferir-pve3`): cada servidor tiene prioridad 2 en su nodo y 1 en los
   otros dos. Cuando su nodo vuelve, regresa a él. ct-nextcloud y OPNsense
   prefieren pve1; ct-zabbix, pve2; ct-web y ct-servizos, pve3.
3. **`strict = true`**: nunca va a un nodo fuera de la lista (los tres
   nodos de `local.servizos`; con `pve2_servizos = false`, solo pve1 y pve3).

### Lo que pasa si cae pve3

```
00:00  pve3 deja de responder
00:xx  pve1 y pve2 siguen teniendo mayoría (2 de 3) → el clúster decide
~01:00 pve3 queda «fenced» (se da por muerto, para no arrancar nada dos veces)
~01:30 ct-web y ct-servizos arrancan en pve1 o pve2, con sus discos de Ceph
       (Ceph sigue escribiendo con 2 copias: min_size 2)
       ... pve3 vuelve ...
       los tres regresan a pve3 (prioridad 2)
```

Lo que **no** aguanta: perder dos nodos a la vez (no hay mayoría ni para el
clúster ni para Ceph), y que pve1 y pve3 caigan juntos (los dos están en el
mismo PC de Eloy: si se apaga ese PC, solo queda pve2, y está solo). Y si cae
pve1, ct-zabbix sigue en pve2 pero sin red hasta que vuelva pve1 (el túnel
de la troncal sale de pve1).

### Qué cambiar y dónde

| Quiero… | Toco… |
|---|---|
| Que un servidor no tenga HA | Quitarlo del `for_each` de `proxmox_haresource.contedores` (filtrar) |
| Que pve2 no lleve servidores | `pve2_servizos = false` en `terraform.tfvars` |
| Más reintentos | `max_restart` / `max_relocate` |
| Probarlo | Modo mantenimiento: `ha-manager crm-command node-maintenance enable pve3` (los contenedores pasan a pve1 en ~45 s) y `... disable pve3` para volver. `ha-manager migrate` a pve1 se rechaza: las reglas son estrictas |

---

## 9. Ansible: conexión y configuración

### Qué es

Configura **por dentro** los contenedores que creó Terraform. Se lanza desde
el PC de Eloy, entra por SSH en cada servidor y no instala ningún agente.

### Lo que necesita para conectarse

| Requisito | Quién lo pone | Cómo comprobarlo |
|---|---|---|
| Llegar a la IP | Ruta `10.10.0.0/16 via 192.168.56.2` en el PC + OPNsense | `ping 10.10.10.12` |
| Entrar por SSH sin contraseña | Terraform mete la clave pública `~/.ssh/id_ed25519.pub` en cada contenedor | `ssh root@10.10.10.12` |
| Saber a quién entrar | `terraform output -raw inventario_ansible > inventario.ini` | `cat inventario.ini` |
| Python en el servidor | El primer play lo instala con `raw` si falta | `ansible servidores -m ping` → `pong` |

### Los ficheros

| Fichero | Para qué |
|---|---|
| `ansible.cfg` | Inventario `inventario.ini`, roles en `roles/`, sin comprobar la huella SSH (los contenedores se recrean), `pipelining` |
| `inventario.ini` | Los 4 servidores con su IP. Lo genera Terraform; fuera de git |
| `inventario.exemplo.ini` | Igual pero de ejemplo, para el `--syntax-check` |
| `requisitos.yml` | Colecciones `community.docker` y `community.general` |
| `group_vars/all.yml` | Variables de todos: dominio, zona horaria, IPs de los demás (del inventario), **versiones de las imágenes Docker**, ajustes de MySQL, **contraseñas** |
| `sitio.yml` | Qué rol va en qué servidor y en qué orden |
| `roles/<rol>/` | Cómo se hace cada cosa |

### Cómo es un rol

```
roles/wordpress/
├── tasks/main.yml        los pasos, en orden
├── templates/*.j2        ficheros con huecos {{ variable }} que Ansible rellena
├── files/                ficheros que se copian tal cual (nginx.conf)
├── handlers/main.yml     reinicios que solo pasan si algo cambió
└── defaults/main.yml     valores por defecto del rol (solo zabbix)
```

Todos los roles de servicio siguen el mismo patrón:

```
1. crear /opt/castrocloud/<servicio>
2. escribir .env con las contraseñas (0600, solo root)
3. escribir la configuración (nginx.conf, named.conf...)    → notify: reiniciar
4. escribir compose.yml desde la plantilla
5. docker compose up (community.docker.docker_compose_v2)
6. esperar a que arranque y configurar la aplicación (occ, wp-cli, API)
```

### Las ideas clave

- **Idempotente**: cada tarea describe un estado («Docker instalado»), no una
  orden. Si ya está, no hace nada (`ok`); si no, lo hace (`changed`). Se puede
  lanzar las veces que haga falta.
- **Las contraseñas se generan solas** la primera vez (`lookup('password')`) en
  `ansible/segredos/` y después se reutilizan. Si se borra esa carpeta, se
  generan otras nuevas y **los servicios ya instalados dejan de cuadrar**.
- **Handlers**: si cambia `nginx.conf`, se reinicia solo Nginx, una vez, al final.
- **`no_log: true`** en las tareas con contraseñas, para que no salgan por
  pantalla.
- En los `compose.yml.j2`, `$$` significa un `$` literal (Docker interpreta `$`).

### Órdenes

```bash
terraform -chdir=../terraform output -raw inventario_ansible > inventario.ini
ansible-galaxy collection install -r requisitos.yml
ansible servidores -m ping                     # ¿llego a todos?
ansible-playbook sitio.yml                     # todo
ansible-playbook sitio.yml --limit ct-web      # un servidor
ansible-playbook sitio.yml --check --diff      # qué cambiaría, sin tocar
```

### Si falla

| Síntoma | Causa probable |
|---|---|
| `unreachable`, *No route to host* | Falta la ruta (el PC se reinició) u OPNsense está apagado |
| `unreachable`, *Permission denied (publickey)* | El contenedor no tiene la clave pública (`ssh_clave_publica`) |
| `failed` en `apt` | El contenedor no sale a Internet (OPNsense o NAT del nodo) |
| `failed` esperando a MySQL o Nextcloud | Poca RAM, tarda: volver a lanzar |

---

## 10. Los servicios uno a uno

Todos viven en `/opt/castrocloud/<servicio>/` dentro de su contenedor, con su
`compose.yml` y su `.env`. Para entrar a mirar: `ssh root@IP`,
`cd /opt/castrocloud/<servicio>`, `docker compose ps` / `docker compose logs`.

### 10.1 Rol `comun` (los 4 servidores)

- Zona horaria `Europe/Madrid`, paquetes básicos.
- **Docker CE** desde el repositorio oficial de Docker (con el plugin `compose`).
- **Agente de Zabbix 2**, configurado para hablar con ct-zabbix, con
  `HostMetadata=castrocloud` (así Zabbix lo da de alta solo) y en el grupo
  `docker` (para vigilar los contenedores).

### 10.2 ct-servizos: lldap y Bind9 (rol `servizos`)

| Contenedor Docker | Puerto | Qué hace |
|---|---|---|
| `lldap` | 3890 (LDAP), 17170 (web) | El **directorio de usuarios**: una sola cuenta por persona para todos los servicios. Usuarios en `ou=people,dc=castrocloud,dc=lan`, grupos en `ou=groups` |
| `bind9` | 53 | **DNS interno** de `castrocloud.lan` (`nextcloud.`, `web.`, `blog.`, `zabbix.`, `ldap.`, los nodos…). Lo demás lo reenvía a 1.1.1.1 y 9.9.9.9 |

Ficheros: `named.conf.j2` (solo responde a `redes_internas`, `forward only`,
`dnssec-validation no` porque el doble NAT rompe las respuestas grandes) y
`zona.j2` (los nombres; las IPs salen del inventario, así que si cambia una IP
se regenera sola).

| Quiero… | Toco… |
|---|---|
| Un nombre DNS nuevo | `roles/servizos/templates/zona.j2` → `--limit ct-servizos` |
| Un usuario nuevo | Web de lldap (`http://10.10.10.13:17170`) o `alta-cliente.sh` |

### 10.3 ct-nextcloud: Nextcloud (rol `nextcloud`)

| Contenedor | Qué hace |
|---|---|
| `db` | MySQL 8.4 (con poca memoria: `mysql_axustes`) |
| `app` | Nextcloud 32 en PHP-FPM. La primera vez se instala solo con el admin y la base de datos |
| `cron` | Tareas de fondo cada 5 minutos |
| `web` | Nginx en el puerto 80, pasa el PHP a `app:9000` |

Después de arrancar, Ansible usa `occ` (la herramienta de Nextcloud) para:
dominios de confianza (la IP y `nextcloud.castrocloud.lan`; sin esto sale el
error «Trusted domain»), idioma gallego, región ES, cron, y **la conexión con
lldap** (`user_ldap`): los usuarios de lldap entran en Nextcloud con su cuenta.

| Quiero… | Toco… |
|---|---|
| Subir el límite de subida o de memoria | `PHP_UPLOAD_LIMIT` / `PHP_MEMORY_LIMIT` en `compose.yml.j2`; también `nginx.conf` si es muy grande |
| Otro dominio de acceso | La lista de `occ config:system:set trusted_domains` en `tasks/main.yml` |
| Otra versión | `imaxe_nextcloud` en `group_vars/all.yml` (Nextcloud solo sube de una versión mayor en una) |

### 10.4 ct-web: WordPress (rol `wordpress`)

| Contenedor | Qué hace |
|---|---|
| `db` | MySQL |
| `app` | WordPress en PHP-FPM |
| `web` | Nginx en 80 y 443 (certificado propio creado con `openssl`, válido 825 días) |
| `cli` | WP-CLI. No queda encendido: se usa con `docker compose run --rm cli wp ...` |

Ansible lo instala con WP-CLI (título, admin, gallego, enlaces legibles) y
mantiene la URL de la web. Protecciones: `DISALLOW_FILE_EDIT` (no se editan
plugins desde el panel), límite de intentos en `wp-login.php`, XML-RPC
cerrado, y la editora (Yara) no puede instalar nada.

| Quiero… | Toco… |
|---|---|
| Un ajuste de Nginx | `roles/wordpress/files/nginx.conf` → `--limit ct-web` (reinicia solo Nginx) |
| Una cuenta de editora | `scripts/alta-editora-web.sh` |
| Publicarla o retirarla de Internet | `scripts/publicar-web.sh` (o `--quitar`) en pve3 |

### 10.5 ct-zabbix: Zabbix (roles `zabbix` e `informe`)

| Contenedor | Puerto | Qué hace |
|---|---|---|
| `db` | — | MySQL con `utf8mb4_bin` (lo exige Zabbix) |
| `server` | 10051 | Recibe los datos de los agentes |
| `web` | 80 | La web de Zabbix |

Ansible configura Zabbix **por su API** (`tasks/api.yml`): cambia la contraseña
de fábrica de Admin, crea la **acción de autorregistro** (todo agente con
`HostMetadata=castrocloud` entra solo, con las plantillas «Linux by Zabbix
agent active» y «Docker by Zabbix agent 2»), desactiva el host de fábrica y
sube el límite de carga (`zabbix_carga_maxima`, porque en LXC la carga se ve la
del nodo).

El rol `informe` instala `informe-zabbix.py` (Python, solo biblioteca
estándar) con un cron a las 07:00: un HTML con CPU, memoria y disco de cada
servidor en 24 horas y los problemas. Guarda 30 días en
`/opt/castrocloud/informes/`.

| Quiero… | Toco… |
|---|---|
| Otras plantillas para los servidores | `zabbix_modelos` en `roles/zabbix/defaults/main.yml` |
| Otro umbral de carga | `zabbix_carga_maxima` |
| Otra hora del informe | El cron en `roles/informe/tasks/main.yml` |

---

## 11. Las copias de seguridad

### Las tres capas

```
01:30  copia-mysql.sh   en cada servidor con MySQL: volcado .sql.gz en /var/backups/mysql (7 días)
02:00  copia-diaria     Proxmox copia TODOS los servidores (sin pararlos) al PBS de pve1
03:30  sync             los PBS de pve2 y pve3 se traen las copias nuevas del de pve1
       ───────────────
       además, en cada PBS: limpieza diaria, poda (7 diarias, 4 semanales, 3 mensuales)
       y verificación los sábados a las 03:00
```

¿Por qué el volcado de MySQL si ya está el PBS? El PBS guarda el servidor
entero; para recuperar solo una base de datos es mucho más cómodo un `.sql.gz`.
Y como se hace a las 01:30, la copia de las 02:00 se lo lleva dentro.

### Quién monta cada cosa

| Pieza | Quién |
|---|---|
| Un PBS por nodo, pool `copias` en RAID-Z1 (sdc-sde), poda, verificación, usuario y tokens, sync en los secundarios | `scripts/configurar-pbs.sh`, en cada nodo (primero pve1) |
| Los PBS como almacenamiento del clúster y la tarea de las 02:00 | Terraform (`copias.tf`), con los datos que imprime el script en `terraform.tfvars` |
| El volcado de MySQL y su cron | Ansible (rol `copias_mysql`) con `scripts/copia-mysql.sh` |
| Probar que se puede restaurar | `scripts/probar-restauracion.sh` en cada nodo: restaura la última copia en un contenedor temporal sin red, comprueba que arranca y lo borra |

Mientras `pbs` esté vacío en `terraform.tfvars`, Terraform **no crea** las
copias (por eso los `count` y el filtro `pbs_activos`).

### Restaurar

- **Un servidor entero**: web de Proxmox → el PBS → elegir la copia → Restore
  (o `pct restore`). Sirve el PBS de cualquier nodo.
- **Una base de datos**: en el servidor,
  `gunzip -c FICHERO.sql.gz | docker compose exec -T db sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot'`.

### Qué cambiar y dónde

| Quiero… | Toco… |
|---|---|
| Otra hora de la copia | `copia_hora` en `variables.tf` |
| Otra retención | `--keep-*` en `configurar-pbs.sh` (y en los PBS ya creados: `proxmox-backup-manager prune-job update`) |
| Otro PBS principal | `pbs_principal` (y rehacer los sync) |
| Más días de volcados de MySQL | `DIAS` en `copia-mysql.sh` |

---

## 12. Los scripts de operación diaria

Lo que se usa cuando el sistema ya está montado:

| Script | Dónde se lanza | Qué hace |
|---|---|---|
| `alta-cliente.sh NOMBRE PLAN usuario[:correo]...` | PC de Eloy | Crea el grupo `cliente-NOMBRE` y los usuarios en lldap (API GraphQL), les pone contraseña aleatoria, les da la cuota del plan en Nextcloud y una carpeta común solo para su grupo. Guarda las contraseñas iniciales en `altas/` (fuera de git). Comprueba el límite de personas del plan |
| `crear-servidor-iaas.sh CLIENTE S/M/L IP "clave"` | En pve1 o pve3 (`ssh root@nodo 'bash -s' < ...`) | Crea una VM para un cliente: clon ligado de una plantilla Debian 13 cloud en Ceph (segundos), en la VLAN 30, IP 10.10.30.100-199, entra con su clave SSH (usuario `cliente`). ID 301-399 |
| `alta-editora-web.sh USUARIO CORREO` | PC de Eloy | Cuenta de editora en WordPress con WP-CLI por SSH. La contraseña solo se muestra |
| `novo-contrasinal-web.sh USUARIO` | PC de Eloy | Contraseña nueva para una cuenta de WordPress |
| `publicar-web.sh [--quitar]` | pve3 | Abre o cierra el acceso desde Internet a WordPress (solo ese puerto) |

Los planes y tamaños están **dentro** de los scripts:

| Quiero… | Toco… |
|---|---|
| Cambiar un plan (personas o GB) | `case "$PLAN"` en `alta-cliente.sh` |
| Cambiar los tamaños S/M/L | `case "${TAMANO^^}"` en `crear-servidor-iaas.sh` |

---

## 13. Los secretos: dónde vive cada uno

Ninguno está en git (lo impide `.gitignore`). Todos en el PC de Eloy:

| Secreto | Dónde | Lo crea |
|---|---|---|
| Token de la API de Proxmox | `terraform/terraform.tfvars` | Eloy, en la web de Proxmox |
| Huellas y tokens del PBS | `terraform/terraform.tfvars` | `configurar-pbs.sh` (los imprime una vez) |
| Contraseña root de los contenedores | `terraform/terraform.tfstate` | Terraform (`random_password`) → `terraform output -raw contrasinal_root` |
| Clave SSH privada | `~/.ssh/id_ed25519` | `ssh-keygen` |
| Contraseñas de lldap, Nextcloud, WordPress, Zabbix, MySQL | `ansible/segredos/` | Ansible, la primera vez |
| Configuración de OPNsense | `ansible/segredos/opnsense-config.xml` | Descarga manual desde OPNsense |
| Contraseñas iniciales de clientes | `altas/*.csv` | `alta-cliente.sh` |

Dentro de cada servidor, las contraseñas están en
`/opt/castrocloud/<servicio>/.env` con permisos 0600.

---

## 14. Recetas: «quiero cambiar X»

| Quiero… | Qué toco | Cómo lo aplico (en el PC de Eloy) |
|---|---|---|
| Más RAM a un servidor | `ram` en `contedores` (`variables.tf`) | `terraform plan` → `apply` |
| Un servidor nuevo con un servicio nuevo | Línea en `contedores` + play en `sitio.yml` + rol nuevo (copiar uno parecido) | `terraform apply` → regenerar inventario → `ansible-playbook sitio.yml --limit ct-nuevo` |
| Subir la versión de una aplicación | `imaxe_*` en `group_vars/all.yml` | `ansible-playbook sitio.yml --limit SERVIDOR` |
| Cambiar la configuración de una aplicación | Su plantilla en `roles/<rol>/templates/` o `files/` | `--limit SERVIDOR` |
| Un nombre DNS nuevo | `roles/servizos/templates/zona.j2` | `--limit ct-servizos` |
| Cambiar la IP o la VLAN de un servidor | `ip` / `vlan` en `contedores` | `terraform apply` → regenerar inventario → `ansible-playbook sitio.yml` entero (DNS, LDAP, Zabbix usan las IPs) |
| Una VLAN nueva | `vlans` + OPNsense + `redes_internas` | `terraform apply` + OPNsense a mano + Ansible |
| Abrir o cerrar tráfico entre redes | Reglas de OPNsense | Web de OPNsense; actualizar `opnsense/LEEME.md` |
| Otra hora de copias | `copia_hora` | `terraform apply` |
| Cambiar los planes del SaaS | `alta-cliente.sh` | Nada: se usa la próxima vez |
| Cambiar los tamaños del IaaS | `crear-servidor-iaas.sh` | Nada: se usa la próxima vez |
| Más disco o RAM a un nodo | VirtualBox con la MV apagada | `VBoxManage modifyvm` / un disco nuevo |
| Otro reparto de servidores entre nodos | `nodo` en `contedores` | `terraform apply` (cambia la regla de HA) y `ha-manager migrate` |

Antes de cada `apply`, mirar el `plan`: **ningún `destroy` ni `must be replaced`
que no se espere**. Y anotar cada cambio en `CAMBIOS-PENDENTES.md` si se hace
desde fuera del PC de Eloy.

---

## 15. Lo que falta y correcciones

Con los servidores ya en las VLANs, las IPs por defecto de los scripts
(`alta-cliente.sh`, `alta-editora-web.sh`, `novo-contrasinal-web.sh`,
`publicar-web.sh`, `crear-servidor-iaas.sh`) son las buenas: se lanzan sin
variables.

**Falta** (detalle en `CAMBIOS-PENDENTES.md`):
- Entrar en Nextcloud con un usuario del LDAP y mirar en Zabbix los cuatro en
  verde.
- Si la HA mueve OPNsense a pve3, la web desde fuera cae hasta cambiar el
  router a pve3 (`publicar-web.sh` ya está en los dos nodos).

Corregido el 2026-12-03: el ejemplo de `terraform.tfvars` (ya no trae un
bloque `contedores` viejo), `probar-restauracion.sh` (prueba el 212 por
defecto) y `preparar-disco-externo.sh` (7 puertos SATA, respeta el disco de
Ceph).
