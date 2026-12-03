# Cómo funciona CastroCloud (versión con Ceph)

Guía para entender **qué hay en cada nodo, por qué está ahí y cómo encaja todo**:
las redes, Ceph, la alta disponibilidad, las copias y el código de Terraform.
Es la versión de `castrocloud2`; lo que aquí se describe como Ceph está en el
código, pero **todavía hay que aplicarlo en el clúster** (`CAMBIOS-PENDENTES.md`).

---

## 1. La foto completa

```
        Equipo Linux de Eloy (VirtualBox)                      PC con Windows (VirtualBox)
┌─────────────────────────┐  ┌─────────────────────────┐      ┌─────────────────────────┐
│ pve1  192.168.0.211     │  │ pve3  192.168.0.213     │      │ pve2  192.168.0.212     │
│                         │  │                         │      │                         │
│  ct-nextcloud (211)     │  │  ct-web       (212)     │      │  (sin servidores)       │
│  OPNsense     (200)     │  │  ct-servizos  (213)     │      │                         │
│                         │  │  ct-zabbix    (214)     │      │                         │
│                         │  │  IaaS clientes          │      │                         │
│  PBS principal          │  │  PBS secundario         │      │  PBS secundario         │
│  Ceph: mon, mgr, OSD    │  │  Ceph: mon, mgr, OSD    │      │  Ceph: mon, OSD         │
└─────────────────────────┘  └─────────────────────────┘      └─────────────────────────┘
        │  wifi de casa 192.168.0.0/24 (gestión de los nodos, web de Proxmox, corosync)  │
        │  troncal con VLANs 192.168.56.0/24 (solo pve1 y pve3, dentro del equipo Linux) │
        │  red de Ceph 10.30.0.0/24 (cable entre los dos equipos: une los tres nodos)    │
```

- **3 nodos de Proxmox VE 9.2**, que son máquinas virtuales de VirtualBox.
- **Los servidores solo viven en pve1 y pve3.** pve2 va lento y tiene poca RAM:
  aporta el tercer voto del clúster, la tercera copia de Ceph y un PBS.
- **Cada servidor es un contenedor LXC con Debian 13** y, dentro, sus programas en
  Docker Compose. OPNsense es la única máquina virtual completa (es FreeBSD).

---

## 2. Qué hace cada servidor

| Servidor | Nodo | Qué lleva | Para qué |
|---|---|---|---|
| **ct-nextcloud** (211) | pve1 | Nginx, Nextcloud, cron, MySQL | El producto: la «oficina en la nube» de los clientes |
| **ct-web** (212) | pve3 | Nginx, WordPress, MySQL | La web de la empresa y el blog (con el Gantt) |
| **ct-servizos** (213) | pve3 | lldap, Bind9 | Usuarios de todos los servicios (LDAP) y DNS interno `castrocloud.lan` |
| **ct-zabbix** (214) | pve3 | Zabbix, MySQL | Vigila todos los servidores y manda el informe diario |
| **OPNsense** (200) | pve1 | OPNsense | Cortafuegos y router entre las VLANs y salida a Internet |
| **IaaS** | pve1 o pve3 | Debian 13 con cloud-init | Servidores virtuales que se alquilan a clientes (S, M, L) |

Cómo se relacionan entre ellos:

```mermaid
flowchart LR
    cliente([Cliente]) -->|navegador| nc[ct-nextcloud]
    nc -->|¿quién es este usuario?| ldap[ct-servizos<br/>lldap]
    nc -->|nombres .lan| dns[ct-servizos<br/>Bind9]
    zbx[ct-zabbix] -.->|vigila| nc
    zbx -.->|vigila| web[ct-web]
    zbx -.->|vigila| ldap
    opn[OPNsense] ---|enruta y filtra| nc
    opn ---|enruta y filtra| web
    opn ---|enruta y filtra| ldap
    opn ---|enruta y filtra| zbx
```

---

## 3. Las cuatro redes

Cada nodo tiene una tarjeta de red por cada red (en VirtualBox, un «adaptador»):

| Red | Tarjeta del nodo | Puente en Proxmox | Para qué sirve |
|---|---|---|---|
| **Wifi de casa** 192.168.0.0/24 | adaptador 1 (`enp0s3`) | `vmbr0` | Entrar a los nodos (web :8006, SSH), corosync (el clúster se habla por aquí) |
| **Troncal** con VLANs | adaptador 2 (`enp0s8`) | `vmbr1` | Donde están los servidores, separados por VLAN |
| **Salida de OPNsense** 10.99.0.0/30 | (interna, sin tarjeta) | `vmbr2` | OPNsense sale a Internet a través del nodo (NAT) |
| **Ceph** 10.30.0.0/24 | adaptador 3 (`enp0s9`) **nuevo** | `vmbr3` **nuevo** | Copias entre discos de Ceph y acceso de los nodos a los discos |

Las VLANs de la troncal (OPNsense es la `.1` de cada una):

| VLAN | Red | Qué hay | Puede hablar con… |
|---|---|---|---|
| sin etiqueta | 192.168.56.0/24 | Administración (PC de Eloy) | todo |
| 10 Servizos | 10.10.10.0/24 | ct-nextcloud, ct-web, ct-servizos | Internet y los demás servicios, **no** el IaaS |
| 20 Xestión | 10.10.20.0/24 | ct-zabbix | todo (tiene que vigilar a todos) |
| 30 IaaS | 10.10.30.0/24 | servidores de clientes | solo Internet y el DNS: **aislados** |

**¿Por qué Ceph va en una red aparte?** Cada vez que un servidor escribe en su
disco, Ceph manda ese dato a los otros dos nodos. Si fuese por la wifi, el
tráfico de Ceph ahogaría al clúster (corosync) y a la web de Proxmox; si se
corta corosync, los nodos creen que los otros se han caído. Con su propia
red, cada cosa tiene su camino.

**¿Por qué un cable?** pve1 y pve3 están en el equipo Linux y pve2 en el PC
con Windows. Las redes internas de VirtualBox no salen del PC, así que hace
falta algo físico que una los dos equipos: el cable Ethernet (o un switch).

---

## 4. Ceph: cómo se guardan los discos

### Antes (castrocloud): replicación de ZFS

Cada servidor tenía su disco en el ZFS de **su** nodo, y cada 5 minutos se
copiaba al otro nodo. Si el nodo caía, el servidor arrancaba en el otro con la
última copia: **se perdían hasta 5 minutos** de cambios.

### Ahora (castrocloud2): Ceph

Los tres nodos juntan un disco cada uno (`/dev/sdf`) en un **único almacenamiento
compartido**, `ceph-datos`. Cada dato se guarda **tres veces, una en cada nodo**.
Todos los nodos ven todos los discos a la vez.

```mermaid
flowchart TB
    ct[ct-web escribe en su disco] --> rbd[(ceph-datos<br/>pool RBD)]
    rbd --> osd1[OSD pve1<br/>copia 1]
    rbd --> osd3[OSD pve3<br/>copia 2]
    rbd --> osd2[OSD pve2<br/>copia 3]
```

Las piezas de Ceph:

| Pieza | Dónde | Qué hace |
|---|---|---|
| **OSD** | un disco por nodo (`/dev/sdf`) | Guarda los datos. Cada OSD tiene una copia de todo |
| **Monitor (mon)** | los tres nodos | Llevan el «mapa» de quién tiene qué. Con 2 de 3 funcionando hay quórum |
| **Gestor (mgr)** | pve1 (activo) y pve3 (reserva) | Estadísticas y el panel de Ceph en la web de Proxmox |
| **Pool `ceph-datos`** | todo el clúster | El almacenamiento que ve Proxmox. `size 3`: tres copias; `min_size 2`: sigue funcionando con dos |

Qué pasa cuando escribe un servidor:

1. El servidor escribe en su disco, que en realidad es un disco de Ceph (RBD).
2. El nodo manda el dato al OSD **principal** de ese trozo.
3. El principal lo copia a los otros dos OSD por la red de Ceph.
4. Cuando las tres copias están escritas, Ceph dice «hecho».

Por eso **pve2 frena las escrituras** (hay que esperar también a su copia). Para
que al menos no frene las lecturas, su OSD tiene `primary-affinity 0`: guarda su
copia pero nunca es el principal, así que las lecturas salen de pve1 o pve3.

**Memoria:** cada OSD está limitado a 1 GB (Ceph usa 4 GB por defecto). Con el
monitor y el gestor, Ceph necesita **unos 2 GB libres en cada nodo**.

---

## 5. Si cae un nodo: alta disponibilidad (HA)

Proxmox vigila los servidores marcados como HA (todos los de la tabla del
apartado 2 menos el IaaS). Reglas:

- Cada servidor **prefiere su nodo** (regla `preferir-pve1` o `preferir-pve3`).
- **Solo puede moverse entre pve1 y pve3** (`strict = true`): nunca a pve2.
- Cuando su nodo vuelve, regresa solo.

Ejemplo: se apaga pve3 de golpe.

```mermaid
sequenceDiagram
    participant pve3
    participant pve1
    participant Ceph
    pve3--xpve1: pve3 deja de responder
    Note over pve1: pve1 y pve2 siguen teniendo quórum (2 de 3)
    pve1->>pve1: espera ~1-2 min (para no arrancar un servidor dos veces)
    pve1->>Ceph: abre los discos de ct-web, ct-servizos y ct-zabbix
    Note over Ceph: siguen 2 copias (pve1 y pve2): min_size 2, funciona
    pve1->>pve1: arranca los tres contenedores
    Note over pve3: cuando vuelve, Ceph le pone al día y HA devuelve los servidores
```

Con Ceph **no se pierde nada**: el disco que abre pve1 es el mismo que usaba pve3
en el momento de la caída.

**Lo que no aguanta:** que caiga el equipo Linux entero, porque se van pve1 y
pve3 a la vez (2 de 3 nodos). En un CPD real cada nodo sería un servidor físico.

---

## 6. Copias de seguridad

Ceph protege contra la caída de un disco o de un nodo, **no** contra borrar algo
por error (el borrado se copia a los tres OSD al momento). Para eso están las copias:

| Hora | Qué | Dónde |
|---|---|---|
| 01:30 | `copia-mysql.sh` vuelca las bases de datos | Dentro de cada servidor con MySQL |
| 02:00 | Copia de todos los contenedores y VM, sin pararlos | PBS de pve1 (principal) |
| 03:30 | Los PBS de pve2 y pve3 se traen las copias nuevas | PBS secundarios |
| 07:00 | Informe de Zabbix | ct-zabbix |

Cada PBS guarda las copias en tres discos propios (`sdc`, `sdd`, `sde`) en RAID-Z1.
`probar-restauracion.sh` restaura una copia en el pool ZFS `datos`, que ahora
queda libre para esto.

Discos de cada nodo:

| Disco | Puerto SATA | Uso |
|---|---|---|
| `sda` | 0 | Sistema (Proxmox) |
| `sdb` | 2 | ZFS `datos`: antes los servidores, ahora libre (pruebas) |
| `sdc`, `sdd`, `sde` | 3, 4, 5 | Copias del PBS (RAID-Z1) |
| `sdf` | 6 **nuevo** | OSD de Ceph |

---

## 7. El código: quién hace qué

```mermaid
flowchart LR
    tf[Terraform<br/>crea las máquinas y la red] --> ans[Ansible<br/>configura lo de dentro]
    sc[Scripts<br/>lo que Terraform no puede] --> tf
    tf -->|inventario.ini| ans
```

- **Scripts:** crean los nodos en VirtualBox, instalan Ceph y el PBS, y hacen el NAT.
- **Terraform:** crea en Proxmox las redes, los contenedores, OPNsense, la HA y las copias.
- **Ansible:** entra en cada contenedor e instala Docker y cada servicio.

### Terraform archivo por archivo

Terraform funciona como una **lista de lo que tiene que existir**. Con
`terraform plan` enseña qué cambiaría; con `terraform apply` lo hace. Guarda lo
que ya creó en `terraform.tfstate` (en el PC de Eloy) para saber qué es suyo.

| Archivo | Qué crea | En lenguaje normal |
|---|---|---|
| `versions.tf` | — | Qué versión de Terraform y qué complementos hacen falta (bpg/proxmox para hablar con Proxmox, random para contraseñas) |
| `provider.tf` | — | Cómo conectarse: la dirección de un nodo y el token de la API |
| `variables.tf` | — | **Todos los datos cambiables**: IPs, RAM, discos, VLANs, Ceph, PBS… Los demás archivos los leen de aquí |
| `almacenamento.tf` | pool ZFS `datos` en los 3 nodos | También define dos listas que usa todo: `nodos` (los 3) y `servizos` (pve1 y pve3) |
| `rede.tf` | `vmbr1` y `vmbr2` en pve1 y pve3 | La troncal con VLANs y la salida de OPNsense |
| `ceph.tf` | `vmbr3` en los 3 nodos | La red de Ceph con la IP de cada nodo (.11, .12, .13) |
| `main.tf` | plantilla Debian, contraseña de root, 4 contenedores | Cada contenedor con su CPU, RAM, disco en `ceph-datos`, VLAN, IP y la clave SSH para Ansible |
| `opnsense.tf` | ISO y VM 200 | La MV de OPNsense con dos tarjetas: salida (`vmbr2`) y troncal (`vmbr1`) |
| `alta-disponibilidade.tf` | recursos HA y reglas | Mete los servidores en la HA y les dice en qué nodo viven |
| `copias.tf` | los 3 PBS y la copia diaria | Conecta cada PBS al clúster y programa la copia de las 02:00 |
| `outputs.tf` | — | Lo que enseña al terminar, sobre todo el `inventario_ansible` |
| `terraform.tfvars.example` | — | Plantilla de los datos secretos (el token). El real no se sube a git |

### En qué orden se crean las cosas

Terraform deduce el orden solo, mirando qué usa a qué:

```mermaid
flowchart TB
    vars[variables.tf] --> red[rede.tf<br/>vmbr1 · vmbr2]
    vars --> cephnet[ceph.tf<br/>vmbr3]
    cephnet -.->|luego configurar-ceph.sh<br/>crea ceph-datos| pool[(ceph-datos)]
    red --> ct[main.tf<br/>contenedores]
    pool --> ct
    red --> opn[opnsense.tf<br/>VM 200]
    pool --> opn
    ct --> ha[alta-disponibilidade.tf]
    opn --> ha
    ct --> out[outputs.tf<br/>inventario]
    out --> ansible[Ansible]
```

El almacenamiento `ceph-datos` **no lo crea Terraform**: el complemento de
Proxmox no sabe instalar Ceph. Por eso primero se crea la red (`vmbr3`), después
se ejecuta `configurar-ceph.sh` en cada nodo, y solo entonces Terraform puede
poner discos en `ceph-datos`.

---

## 8. Una petición de principio a fin

Alguien abre la web de CastroCloud desde fuera de casa:

```mermaid
flowchart LR
    u([Navegador]) -->|puerto público| r[Router de casa]
    r --> p3[pve3 :8443<br/>publicar-web.sh]
    p3 --> w[ct-web :443<br/>Nginx → WordPress]
    w --> db[(MySQL de ct-web)]
    w -.->|disco| c[(ceph-datos)]
```

Y un cliente que entra en Nextcloud con su usuario:

1. El navegador llega a **ct-nextcloud** (Nginx).
2. Nextcloud pregunta a **lldap** (ct-servizos) si el usuario y la contraseña son buenos.
3. Si lo son, abre sus archivos, guardados en el disco del contenedor, **en Ceph**.
4. **Zabbix** vigila por detrás que el servidor no se quede sin CPU, RAM o disco.

---

## 9. Palabras que salen mucho

| Palabra | Qué es |
|---|---|
| **Nodo** | Cada servidor de Proxmox (pve1, pve2, pve3) |
| **Quórum** | Mayoría de nodos vivos (2 de 3). Sin quórum, el clúster no toca nada para no estropearlo |
| **Corosync** | El programa con el que los nodos se dicen «sigo vivo» |
| **LXC** | Contenedor: comparte el núcleo del nodo, gasta menos que una VM |
| **Puente (`vmbrN`)** | Un switch virtual dentro del nodo al que se enchufan los servidores |
| **VLAN** | Redes separadas por el mismo cable, cada una con su etiqueta (10, 20, 30) |
| **OSD** | Un disco de Ceph y el programa que lo gestiona |
| **Pool** | Grupo de datos de Ceph con sus reglas (número de copias) |
| **RBD** | Disco virtual guardado en Ceph; es lo que usan los servidores |
| **HA** | Alta disponibilidad: arrancar un servidor en otro nodo si el suyo cae |
| **PBS** | Proxmox Backup Server: guarda las copias de seguridad |
