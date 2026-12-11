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
5. [El almacenamiento: Ceph, PBS y local](#5-el-almacenamiento-ceph-pbs-y-local)
6. [Terraform: cómo funciona](#6-terraform-cómo-funciona)
7. [Los contenedores LXC](#7-los-contenedores-lxc)
8. [La alta disponibilidad](#8-la-alta-disponibilidad)
9. [Ansible: conexión e instalación de paquetes](#9-ansible-conexión-e-instalación-de-paquetes)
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
4. Redes y almacenamiento     vmbr1/2/3, Ceph                        Terraform + scripts en los nodos
   de cada nodo                                                      (configurar-nat, configurar-ceph)
5. Servidores                 4 LXC + VM OPNsense + HA + copias      Terraform
6. Paquetes de cada servidor  Nginx, PHP, MariaDB, OpenLDAP, Bind9,  Ansible (solo apt, sin configurar)
                              Zabbix... de Debian
7. Configuración              OPNsense, DNS, LDAP, Nextcloud,        Yara, a mano, con la guía
                              WordPress, Zabbix                      «Guía de configuración dos servizos»
8. Operación diaria           altas de clientes, IaaS, web           LAM, Nextcloud, scripts
```

Ya **no hay Docker**: desde el 2026-12-11 (tutoría) la cadena es Proxmox →
Terraform → Ansible → servicios, y cada servicio es un paquete de Debian
instalado directamente en su contenedor LXC.

La regla de oro para saber qué tocar: **¿en qué capa está lo que quieres
cambiar?** Si es «cuánta RAM tiene un servidor», capa 5 → Terraform. Si es
«qué paquetes lleva un servidor», capa 6 → Ansible. Si es «un nombre DNS
nuevo» o «la versión de Nextcloud», capa 7 → a mano en el servidor (guía de
Yara). Si es «otro disco en la MV», capa 2 → scripts de VirtualBox.

### Estado actual (importante)

Desde el 2026-12-11 el clúster está **al día con el código**:

| Cambio | En el clúster real |
|---|---|
| **Ceph** | Aplicado: 3 mon, 3 OSD, los 4 contenedores y OPNsense con disco en `ceph-datos`. Los discos de Ceph de pve1 y pve3 están en el NVMe; el de pve2 tiene 40 GB |
| **VLANs** | Aplicado en Proxmox: los servidores están en 10.10.10.x y 10.10.20.x; las IPs de la wifi (192.168.0.231-234) ya no existen |
| **pve2 como nodo completo** (2026-12-06) | Aplicado: pve2 en un PC nuevo con Windows (8 GB, 4 núcleos, virtualización anidada), lleva ct-zabbix; la troncal va por el cable y a pve2 le llega por un túnel VXLAN desde pve1 |
| **Sin Docker** (2026-12-11) | Aplicado: los 4 contenedores se recrearon limpios con Terraform y Ansible solo les instaló los paquetes de Debian, **sin configurar** |
| **OPNsense de fábrica** (2026-12-11) | Reseteado: lo configura Yara (guía, apartado 3). Hasta entonces las VLANs no tienen pasarela ni salida, y la web no se ve desde fuera (falta el Destination NAT, guía 8.1) |
| **Pool ZFS `datos` quitado** (2026-12-11) | Aplicado: todo el almacenamiento de los servidores está en Ceph |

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
| 2 | `/dev/sdb` | Sin uso (era el pool ZFS `datos`, quitado el 2026-12-11) |
| 3, 4, 5 | `/dev/sdc`, `sdd`, `sde` | Las copias del PBS en RAID-Z1 |
| 6 | `/dev/sdf` | El OSD de Ceph |

> Por eso los scripts usan `/dev/sdb`, `sdc-sde` y `sdf` a ciegas: el puerto
> SATA fija el nombre. **Si cambias un disco de puerto, cambia su nombre** y hay
> que cambiar la variable que lo usa (`DISCOS` de `configurar-pbs.sh`, `DISCO`
> de `configurar-ceph.sh`).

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
| Otra VLAN o cambiar un rango | `vlans` en `variables.tf` **y** OPNsense (interfaz, IP, reglas) **y** `allow-query` de Bind en ct-servizos (`/etc/bind/named.conf.options`: Bind solo responde a esas redes) |
| Pasar un servidor a otra VLAN | Su `vlan` e `ip` en `contedores` → `terraform apply` → regenerar inventario; después, a mano, la zona DNS, las reglas de OPNsense y la IP del servidor en Zabbix |
| Cambiar los DNS que usan los contenedores | `dns` en `variables.tf` (al crearlos) y `forwarders` en `/etc/bind/named.conf.options` de ct-servizos (los reenviadores de Bind) |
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
  (`https://192.168.56.2`): interfaces, VLANs, IPs y reglas. Terraform no sabe
  configurar OPNsense por dentro.
- El 2026-12-11 OPNsense se **reseteó a fábrica** y lo configura Yara siguiendo
  la guía de configuración de los servicios (apartado 3).
  `opnsense/LEEME.md` describe la configuración de antes y sirve de referencia.
- La configuración final se descarga (System → Configuration → Backups) y se
  guarda **fuera del repositorio**, porque lleva contraseñas.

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
| Una regla nueva | Web de OPNsense → Firewall → Rules; anotarla en la guía de Yara (apartado 3) y descargar de nuevo el `config.xml` |
| Más RAM o disco para OPNsense | `opnsense` en `variables.tf` → `terraform apply` |
| Otra versión de la ISO | `opnsense_iso` (URL y SHA-256). Solo afecta a instalaciones nuevas |

---

## 5. El almacenamiento: Ceph, PBS y local

### Los tres almacenamientos

| Nombre en Proxmox | Qué es | Dónde está | Para qué |
|---|---|---|---|
| `local` | Carpeta en el disco del sistema de cada nodo | Cada nodo, separado | Plantillas LXC, ISOs |
| `ceph-datos` | Pool de Ceph (RBD) | Repartido entre los tres nodos, 3 copias | **Los discos de todos los servidores** |
| `pbs-pveN` | Proxmox Backup Server | Cada nodo, ZFS RAID-Z1 en sus discos propios (sdc-sde) | Copias (apartado 11) |

El pool ZFS `datos` (almacenamiento `zfs-datos`, en `/dev/sdb`) se quitó el
2026-12-11: desde Ceph ya no guardaba nada. Los PBS siguen con ZFS en sus
discos, **fuera de Ceph a propósito**: si Ceph falla, las copias no caen con él.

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
| Pool ZFS `copias` de cada PBS | `scripts/configurar-pbs.sh` (apartado 11) |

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
| `depends_on` | Orden explícito cuando no hay referencia | Las reglas de HA esperan a los puentes `vmbr1` y `vmbr2` (un nodo nuevo los necesita antes de recibir servidores) |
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
| `almacenamento.tf` | Solo `locals`: los nodos y el reparto de los servidores | `nodos_servizos`, `pve2_servizos`, `reparto_pve2` |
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
vmbr3 (Ceph): sin dependencias
```

---

## 7. Los contenedores LXC

### Qué es

Los cuatro servidores de los servicios. Todos salen del mismo recurso
(`main.tf`) y de la misma tabla (`contedores` en `variables.tf`):

| Nombre | ID | Nodo preferido | VLAN | IP | RAM | Disco | CPU | Lleva |
|---|---|---|---|---|---|---|---|---|
| ct-nextcloud | 211 | pve1 | servizos | 10.10.10.11 | 1536 MB | 10 GB | 2 | Nginx + PHP 8.4 + MariaDB (para Nextcloud) |
| ct-web | 212 | pve3 | servizos | 10.10.10.12 | 512 MB | 8 GB | 1 | Nginx + PHP 8.4 + MariaDB (para WordPress) |
| ct-servizos | 213 | pve3 | servizos | 10.10.10.13 | 512 MB | 3 GB | 1 | OpenLDAP + LDAP Account Manager + Bind9 |
| ct-zabbix | 214 | pve2 | xestion | 10.10.20.11 | 1024 MB | 6 GB | 1 | Zabbix 7.0 + Nginx + PHP 8.4 + MariaDB |

(ct-zabbix está en pve3 en `variables.tf`, pero con `pve2_servizos = true`
`reparto_pve2` lo manda a pve2.)

### Qué le pone Terraform a cada uno

- **Sin privilegios** (`unprivileged = true`): root dentro del contenedor no
  es root en el nodo. Más seguro.
- **`nesting = true`**: aunque ya no hay Docker, el systemd de Debian 13 lo
  necesita en los contenedores sin privilegios (Proxmox lo activa por defecto
  en los contenedores nuevos).
- **Disco en Ceph**, **red en `vmbr1` con la etiqueta de su VLAN**, pasarela
  la `.1` de la VLAN (OPNsense).
- **Plantilla Debian 13** descargada en cada nodo (el almacenamiento `local` no
  es compartido) y comprobada con SHA-512.
- **Contraseña root aleatoria** (solo para emergencias por consola) y **la clave
  SSH pública** del PC de Eloy (para Ansible).
- **Arranque con el nodo** (`start_on_boot`).

Un contenedor recién creado por Terraform está **vacío**: Debian, red y SSH.
Ansible le instala los paquetes (apartado 9) y Yara los configura (apartado 10).

### Qué cambiar y dónde

| Quiero… | Toco… | Efecto |
|---|---|---|
| Más RAM o CPU | `ram` / `nucleos` en `contedores` | `apply` en el sitio, sin recrear |
| Más disco | `disco` (solo hacia arriba) | En el sitio |
| Un servidor nuevo | Una línea más en `contedores` + `ansible/host_vars/<servidor>.yml` con sus paquetes | Se crea, entra solo en el inventario y en la HA |
| Cambiar su nodo preferido | `nodo` | Cambia la regla de HA; el contenedor no se recrea (`ignore_changes`) |
| Cambiar su IP | `ip` (y `vlan` si cambia de red) | En el sitio, pero luego hay que regenerar el inventario y cambiar a mano el DNS, OPNsense y Zabbix |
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

## 9. Ansible: conexión e instalación de paquetes

### Qué es

Instala **los paquetes de Debian** en los contenedores que creó Terraform. Se
lanza desde el PC de Eloy, entra por SSH en cada servidor y no instala ningún
agente. **No configura ningún servicio** ni genera contraseñas: cada programa
queda como lo deja el paquete, y la configuración la hace Yara a mano
(apartado 10).

### Lo que necesita para conectarse

| Requisito | Quién lo pone | Cómo comprobarlo |
|---|---|---|
| Llegar a la IP | Ruta `10.10.0.0/16 via 192.168.56.2` en el PC + OPNsense configurado | `ping 10.10.10.12` |
| Entrar por SSH sin contraseña | Terraform mete la clave pública `~/.ssh/id_ed25519.pub` en cada contenedor | `ssh root@10.10.10.12` |
| Saber a quién entrar | `terraform output -raw inventario_ansible > inventario.ini` | `cat inventario.ini` |
| Python en el servidor | El play lo instala con `raw` si falta | `ansible servidores -m ping` → `pong` |
| Salida a Internet (para `apt`) | OPNsense + NAT del nodo | `ssh root@10.10.10.12 apt update` |

### Los ficheros

| Fichero | Para qué |
|---|---|
| `ansible.cfg` | Inventario `inventario.ini`, roles en `roles/`, sin comprobar la huella SSH (los contenedores se recrean), `pipelining` |
| `inventario.ini` | Los 4 servidores con su IP. Lo genera Terraform; fuera de git |
| `inventario.exemplo.ini` | Igual pero de ejemplo, para el `--syntax-check` |
| `requisitos.yml` | Colección `community.general` (para la zona horaria) |
| `group_vars/all.yml` | Solo la zona horaria (`Europe/Madrid`) |
| `host_vars/<servidor>.yml` | **La lista `paquetes` de cada servidor** (apartado 10) |
| `sitio.yml` | Un solo play para los 4 servidores con los roles `comun` y `paquetes` |
| `roles/comun/` | Zona horaria, `apt dist-upgrade`, utilidades (`curl`, `unzip`, `nano`, `dnsutils`) y `zabbix-agent2` |
| `roles/paquetes/` | Instala la lista `paquetes` del servidor. A `slapd` le responde antes por debconf (`slapd/no_configuration`) para que quede instalado **sin base de datos** |

Los roles antiguos de Docker (`nextcloud`, `wordpress`, `servizos`, `zabbix`,
`copias_mysql`, `informe`) se borraron el 2026-12-11; siguen en el historial
de git.

### Las ideas clave

- **Idempotente**: cada tarea describe un estado («Nginx instalado»), no una
  orden. Si ya está, no hace nada (`ok`); si no, lo hace (`changed`). La
  segunda ejecución da `changed=0`.
- **Solo apt**: añadir o quitar un programa es cambiar la lista de
  `host_vars/<servidor>.yml`. Todo sale de los repositorios de Debian 13 (Zabbix
  incluido, la versión 7.0 de Debian).
- **Sin secretos**: Ansible ya no genera ni guarda contraseñas. La carpeta
  `ansible/segredos/` es del montaje antiguo y no se usa.
- **`ansible-playbook sitio.yml` también actualiza** los servidores
  (`dist-upgrade`).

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
| `unreachable`, *No route to host* | Falta la ruta (el PC se reinició) u OPNsense está apagado o sin configurar |
| `unreachable`, *Permission denied (publickey)* | El contenedor no tiene la clave pública (`ssh_clave_publica`) |
| `failed` en `apt` | El contenedor no sale a Internet (OPNsense o NAT del nodo) |
| `No package matching` | Nombre mal escrito en `host_vars` (buscarlo con `apt-cache search`) |

---

## 10. Los servicios uno a uno

Ansible deja en cada servidor los paquetes **con la configuración de
fábrica**. La configuración la hace **Yara a mano**, desde su casa por la VPN
WireGuard del PC de Eloy (`scripts/vpn-wireguard.sh`), siguiendo
`documentos/Guía de configuración dos servizos.md`. Este apartado dice qué hay
en cada servidor; el «cómo se configura» está en esa guía (los números entre
paréntesis son sus apartados).

Para entrar a mirar: `ssh root@IP` (o la consola del contenedor en Proxmox),
`systemctl status SERVICIO`, `journalctl -u SERVICIO`.

### 10.1 Los 4 servidores (rol `comun`)

- Zona horaria `Europe/Madrid`, sistema al día y utilidades.
- **Agente de Zabbix 2** de fábrica (`Server=127.0.0.1`). Yara lo apunta a
  ct-zabbix con `HostMetadata=castrocloud` para que Zabbix lo dé de alta solo
  (guía 9).

### 10.2 ct-servizos: OpenLDAP, LAM y Bind9

| Paquete | Puerto | Qué hace | Lo configura Yara |
|---|---|---|---|
| `slapd`, `ldap-utils` | 389 | **OpenLDAP**, el directorio de usuarios: una sola cuenta por persona. Se instala sin base de datos | `dpkg-reconfigure slapd`: dominio `castrocloud.lan`, base `dc=castrocloud,dc=lan` (guía 5) |
| `ldap-account-manager` | 80 (Apache) | **LDAP Account Manager**, la web para gestionar usuarios y grupos: `http://10.10.10.13/lam` | Perfil del servidor, `ou=usuarios` y `ou=grupos` (grupos `posixGroup`) (guía 6) |
| `bind9` | 53 | **DNS interno** de `castrocloud.lan` (`nextcloud.`, `web.`, `blog.`, `zabbix.`, `ldap.`, `lam.`…). Lo demás lo reenvía a 1.1.1.1 y 9.9.9.9 | Zona en `/etc/bind/db.castrocloud.lan`; `named.conf.options` con `allow-query` solo para las redes internas, `forward only` y `dnssec-validation no` (el doble NAT rompe las respuestas grandes) (guía 4) |

lldap (el directorio en Docker de antes) se sustituyó por OpenLDAP + LAM:
son paquetes de Debian y conocidos.

| Quiero… | Toco… |
|---|---|
| Un nombre DNS nuevo | `/etc/bind/db.castrocloud.lan` (subir la serie) → `named-checkzone` → `systemctl restart named` |
| Un usuario o un grupo nuevo | Web de LAM |

### 10.3 ct-nextcloud: Nextcloud

| Paquete | Para qué |
|---|---|
| `nginx` | Servidor web en el puerto 80 |
| `php-fpm` (8.4) y extensiones (`mysql`, `gd`, `curl`, `mbstring`, `intl`, `zip`, `xml`, `bcmath`, `gmp`, `imagick`, `apcu`, `ldap`) | Lo que pide Nextcloud (`php-ldap` para el directorio) |
| `mariadb-server` | Base de datos |

Nextcloud **no tiene paquete adecuado en Debian**: Yara lo descarga de la web
oficial en `/var/www/nextcloud`, crea la base de datos, el sitio de Nginx y
lo instala con el asistente; después pone el cron, la caché APCu, los
dominios de confianza (sin ellos sale el error «Trusted domain») y la
**conexión con OpenLDAP** (app `user_ldap`): los usuarios del LDAP entran en
Nextcloud con su cuenta (guía 7).

| Quiero… | Toco… |
|---|---|
| Subir el límite de subida o de memoria | `/etc/php/8.4/fpm/php.ini` y `client_max_body_size` en el sitio de Nginx |
| Otro dominio de acceso | `occ config:system:set trusted_domains` |
| Otra versión | El actualizador de Nextcloud (web de administración); PHP, Nginx y MariaDB se actualizan con apt |

### 10.4 ct-web: WordPress

| Paquete | Para qué |
|---|---|
| `nginx` | Puertos 80 y 443 (certificado propio creado con `openssl`, válido 825 días) |
| `php-fpm` (8.4) y extensiones | WordPress |
| `mariadb-server` | Base de datos |

WordPress lo descarga Yara en gallego en `/var/www/wordpress` (guía 8).
Protecciones del sitio de Nginx y de `wp-config.php`: `DISALLOW_FILE_EDIT`
(no se editan plugins desde el panel), límite de intentos en `wp-login.php`
y XML-RPC cerrado.

| Quiero… | Toco… |
|---|---|
| Un ajuste de Nginx | `/etc/nginx/sites-available/wordpress` → `nginx -t` → `systemctl reload nginx` |
| Una cuenta de editora | Web de WordPress → Usuarios → Engadir (rol Editor) |
| Publicarla o retirarla de Internet | `scripts/publicar-web.sh` (o `--quitar`) en pve1 y pve3, y el Destination NAT de OPNsense (guía 8.1) |

### 10.5 ct-zabbix: Zabbix

| Paquete | Puerto | Qué hace |
|---|---|---|
| `zabbix-server-mysql` | 10051 | Zabbix 7.0 de Debian: recibe los datos de los agentes. Trae el esquema de la base de datos |
| `zabbix-frontend-php`, `nginx`, `php-fpm` | 80 | La web de Zabbix |
| `mariadb-server` | — | Base de datos (`utf8mb4_bin`, lo exige Zabbix) |

Yara crea la base de datos e importa el esquema, pone la contraseña en
`zabbix_server.conf`, el sitio de Nginx y el asistente web, cambia la
contraseña de `Admin`, apunta los cuatro agentes y crea la **acción de
autorregistro**: todo agente con `HostMetadata=castrocloud` entra solo con la
plantilla «Linux by Zabbix agent» (guía 9).

El informe diario en Python (`informe-zabbix.py`) se quitó el 2026-12-11
(el proyecto no lleva Python propio).

| Quiero… | Toco… |
|---|---|
| Otras plantillas para los servidores | La acción de autorregistro (Alerts → Actions → Autoregistration) |
| Otro umbral de carga | Las macros de la plantilla del servidor en la web de Zabbix |

---

## 11. Las copias de seguridad

### Las capas

```
02:00  copia-diaria     Proxmox copia TODOS los servidores (sin pararlos) al PBS de pve1
                        (si el clúster estaba apagado a esa hora, se hace al arrancar: repeat_missed)
03:30  sync             los PBS de pve2 y pve3 se traen las copias nuevas del de pve1
       ───────────────
       además, en cada PBS: limpieza diaria, poda (7 diarias, 4 semanales, 3 mensuales)
       y verificación los sábados a las 03:00
```

Los PBS guardan las copias en un pool ZFS RAID-Z1 en sus propios discos
(sdc-sde), **fuera de Ceph a propósito**. El volcado diario de MySQL
(`copia-mysql.sh`) se quitó con Docker el 2026-12-11: el PBS ya guarda el
servidor entero, con la base de datos dentro.

### Quién monta cada cosa

| Pieza | Quién |
|---|---|
| Un PBS por nodo, pool `copias` en RAID-Z1 (sdc-sde), poda, verificación, usuario y tokens, sync en los secundarios | `scripts/configurar-pbs.sh`, en cada nodo (primero pve1) |
| Los PBS como almacenamiento del clúster y la tarea de las 02:00 | Terraform (`copias.tf`), con los datos que imprime el script en `terraform.tfvars` |
| Probar que se puede restaurar | A mano, desde la web de Proxmox (abajo) |

Mientras `pbs` esté vacío en `terraform.tfvars`, Terraform **no crea** las
copias (por eso los `count` y el filtro `pbs_activos`).

### Restaurar

- **Un servidor entero**: web de Proxmox → el almacenamiento `pbs-pveN` →
  Backups → elegir la copia → **Restore** (o `pct restore`). Sirve el PBS de
  cualquier nodo.
- **Probar una copia sin tocar el original**: Restore con **otro ID** (por
  ejemplo, 999) en `ceph-datos`, sin arrancarlo al terminar; quitarle la red
  (Network → borrar `net0`), arrancarlo, comprobar que funciona y borrarlo.
- **Ficheros sueltos**: en la misma lista de copias, **File Restore**:
  se navega por la copia y se descarga lo que haga falta.
- **Una base de datos**: no hay volcados automáticos. Se restaura el servidor
  con otro ID y se saca la base de datos con `mariadb-dump`, o se hace un
  volcado a mano antes de un cambio arriesgado.

### Qué cambiar y dónde

| Quiero… | Toco… |
|---|---|
| Otra hora de la copia | `copia_hora` en `variables.tf` |
| Otra retención | `--keep-*` en `configurar-pbs.sh` (y en los PBS ya creados: `proxmox-backup-manager prune-job update`) |
| Otro PBS principal | `pbs_principal` (y rehacer los sync) |

---

## 12. Los scripts de operación diaria

Lo que se usa cuando el sistema ya está montado:

| Script | Dónde se lanza | Qué hace |
|---|---|---|
| `crear-servidor-iaas.sh CLIENTE S/M/L IP "clave"` | En pve1 o pve3 (`ssh root@nodo 'bash -s' < ...`) | Crea una VM para un cliente: clon ligado de una plantilla Debian 13 cloud en Ceph (segundos), en la VLAN 30, IP 10.10.30.100-199, entra con su clave SSH (usuario `cliente`). ID 301-399 |
| `publicar-web.sh [--quitar]` | pve1 y pve3 | Abre o cierra el acceso desde Internet a WordPress (solo ese puerto) |
| `vpn-wireguard.sh [--quitar]` | PC de Eloy (sudo, `ENDPOINT=`) | VPN WireGuard para que Yara llegue a los nodos, a OPNsense y a las VLANs; deja `vpn/yara.conf` (fuera de git) |

Los scripts de servicios (`alta-cliente.sh`, `alta-editora-web.sh`,
`novo-contrasinal-web.sh`, `copia-mysql.sh`, `informe-zabbix.py`,
`probar-restauracion.sh`) se borraron el 2026-12-11 con Docker; siguen en el
historial de git. Lo que hacían se hace ahora desde la web de cada programa:

| Tarea | Cómo |
|---|---|
| Alta de un cliente | LAM: un grupo `cliente-NOMBRE` y sus usuarios; en Nextcloud, la cuota del plan a cada usuario (Usuarios → Cuota) |
| Cuenta de editora de la web o contraseña nueva | Web de WordPress → Usuarios |
| Probar una restauración | Web de Proxmox (apartado 11) |

| Quiero… | Toco… |
|---|---|
| Cambiar un plan (personas o GB) | Nada en el código: es la cuota que se pone en Nextcloud al dar de alta |
| Cambiar los tamaños S/M/L | `case "${TAMANO^^}"` en `crear-servidor-iaas.sh` |

---

## 13. Los secretos: dónde vive cada uno

Ninguno está en git (lo impide `.gitignore`):

| Secreto | Dónde | Lo crea |
|---|---|---|
| Token de la API de Proxmox | `terraform/terraform.tfvars` (PC de Eloy) | Eloy, en la web de Proxmox |
| Huellas y tokens del PBS | `terraform/terraform.tfvars` (PC de Eloy) | `configurar-pbs.sh` (los imprime una vez) |
| Contraseña root de los contenedores | `terraform/terraform.tfstate` (PC de Eloy) | Terraform (`random_password`) → `terraform output -raw contrasinal_root` |
| Clave SSH privada | `~/.ssh/id_ed25519` (PC de Eloy) | `ssh-keygen` |
| Claves de la VPN y `yara.conf` | `vpn/` (PC de Eloy) | `vpn-wireguard.sh` |
| Contraseñas de OPNsense, OpenLDAP, LAM, Nextcloud, WordPress, Zabbix y MariaDB | Gestor de contraseñas de Yara | Yara, al configurar cada servicio |
| Configuración de OPNsense | Descarga fuera del repositorio | Descarga manual desde OPNsense |

Dentro de cada servidor, las contraseñas de las bases de datos están en la
configuración de cada programa (`config.php` de Nextcloud, `wp-config.php`,
`zabbix_server.conf`). `ansible/segredos/` y `altas/` quedan del montaje con
Docker y ya no se usan.

---

## 14. Recetas: «quiero cambiar X»

| Quiero… | Qué toco | Cómo lo aplico |
|---|---|---|
| Más RAM a un servidor | `ram` en `contedores` (`variables.tf`) | `terraform plan` → `apply` |
| Un servidor nuevo con un servicio nuevo | Línea en `contedores` + `ansible/host_vars/ct-nuevo.yml` con sus paquetes | `terraform apply` → regenerar inventario → `ansible-playbook sitio.yml --limit ct-nuevo` → configurarlo a mano (y añadirlo a la guía de Yara) |
| Instalar un paquete más | `paquetes` en `host_vars/<servidor>.yml` | `ansible-playbook sitio.yml --limit SERVIDOR` |
| Actualizar los paquetes | Nada | `ansible-playbook sitio.yml` (hace `dist-upgrade`) |
| Subir la versión de Nextcloud o WordPress | Nada en el código | Su actualizador, desde la web de administración |
| Cambiar la configuración de un servicio | Sus ficheros en el servidor (`/etc/nginx/`, `/etc/bind/`, `/etc/zabbix/`…) | A mano; anotarlo en la guía de Yara |
| Un nombre DNS nuevo | `/etc/bind/db.castrocloud.lan` en ct-servizos | Subir la serie y `systemctl restart named` |
| Cambiar la IP o la VLAN de un servidor | `ip` / `vlan` en `contedores` | `terraform apply` → regenerar inventario → a mano: zona DNS, reglas de OPNsense, IP en Zabbix |
| Una VLAN nueva | `vlans` + OPNsense + `allow-query` de Bind | `terraform apply` + OPNsense y Bind a mano |
| Abrir o cerrar tráfico entre redes | Reglas de OPNsense | Web de OPNsense; actualizar la guía de Yara (apartado 3) |
| Otra hora de copias | `copia_hora` | `terraform apply` |
| Cambiar los planes del SaaS | La cuota de cada usuario en Nextcloud | A mano, al dar de alta |
| Cambiar los tamaños del IaaS | `crear-servidor-iaas.sh` | Nada: se usa la próxima vez |
| Más disco o RAM a un nodo | VirtualBox con la MV apagada | `VBoxManage modifyvm` / un disco nuevo |
| Otro reparto de servidores entre nodos | `nodo` en `contedores` | `terraform apply` (cambia la regla de HA) y `ha-manager migrate` |

Antes de cada `apply`, mirar el `plan`: **ningún `destroy` ni `must be replaced`
que no se espere**. Y anotar cada cambio en `CAMBIOS-PENDENTES.md` si se hace
desde fuera del PC de Eloy.

---

## 15. Lo que falta y correcciones

**Cambiado el 2026-12-11 (tutoría):** estructura Proxmox → Terraform →
Ansible → servicios, **sin Docker**. Los 4 contenedores se recrearon limpios,
Ansible solo instala paquetes, lldap pasó a OpenLDAP + LAM, se quitaron el
pool ZFS `datos`, los volcados de MySQL, el informe en Python y los scripts
de servicios, y OPNsense volvió a fábrica.

**Falta** (detalle en `CAMBIOS-PENDENTES.md`):
- Que Yara configure OPNsense y todos los servicios con su guía (hasta
  entonces las VLANs no tienen salida ni se llega a ellas desde el PC).
- Después: entrar en Nextcloud con un usuario del LDAP, ver en Zabbix los
  cuatro en verde y la web desde fuera (Destination NAT).
- Ampliar los discos de copias del PBS de pve2 (1 GB cada uno, se quedan
  cortos).
- IP flotante de la web (`ip-flotante.sh`, preparada sin aplicar): mientras
  tanto, si la HA mueve OPNsense a pve3, la web desde fuera cae hasta cambiar
  el router a pve3 (`publicar-web.sh` ya está en los dos nodos).

Las IPs por defecto de los scripts que quedan (`publicar-web.sh`,
`crear-servidor-iaas.sh`) ya son las de las VLANs: se lanzan sin variables.

Corregido el 2026-12-03: el ejemplo de `terraform.tfvars` (ya no trae un
bloque `contedores` viejo) y `preparar-disco-externo.sh` (7 puertos SATA,
respeta el disco de Ceph).
