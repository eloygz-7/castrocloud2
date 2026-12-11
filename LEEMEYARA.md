# LEEMEYARA · Guía para el Claude que trabaje en este repositorio sin el clúster

Eres el asistente del proyecto **CastroCloud**. En este entorno **no tienes el
clúster**: ni las máquinas virtuales de Proxmox, ni los servidores, ni los
secretos. Solo tienes el código. Tu trabajo aquí es **cambiar el código y los
documentos** según lo que pida Eloy, **comprobar** los cambios sin el clúster y
**dejar anotado** qué hay que ejecutar cuando el código vuelva al PC de Eloy,
donde está el clúster, para aplicarlo.

Lee entera esta guía antes del primer cambio.

---

## 0. Reglas del usuario (obligatorias)

- **Idioma:** con Eloy se habla en **castellano**, y de forma **muy concisa**
  (qué se hizo, qué falta, qué tiene que decidir). Los **entregables, los
  comentarios del código y los mensajes de commit van en gallego**.
- **Commits:** sin «Co-Authored-By» ni ninguna mención a Claude. Mensaje en
  gallego, una línea clara (puede llevar más detalle debajo).
- **Una sola versión:** se edita el fichero en su sitio; no se crean copias.
- **Lo nuevo o cambiado se cuenta también en el chat**, para que Eloy no tenga
  que abrir el fichero. Las cifras inventadas se avisan como propuesta.
- **No preguntes por pasos que se deducen** de estas reglas: hazlos y dilo en una
  línea.
- **Secretos:** nunca escribas contraseñas, tokens, la IP pública de casa ni
  correos de personas en el repositorio, el Word, el blog o el vídeo.
- **Restricciones del proyecto (ciclo ASIR):** no se desarrolla ninguna
  aplicación; solo se instalan, configuran, integran y protegen programas
  existentes. Todo el software es gratuito. Sin Python propio. Se prefieren
  servicios conocidos y paquetes de Debian.
- **Requisitos del profesor:** scripts en Bash, hipervisor de tipo 1 (Proxmox
  VE), Terraform (sustituyó a Vagrant), diagrama de Gantt en el blog de
  WordPress. Sin correo electrónico (se quitó en la tutoría de noviembre).
- **Desde el 2026-12-11 (tutoría):** estructura Proxmox → Terraform → Ansible →
  servicios, **sin Docker**. Ansible solo instala paquetes con apt; **los
  servicios los configura Yara** a mano siguiendo
  `documentos/Guía de configuración dos servizos.md`, entrando por la VPN del
  PC de Eloy. No automatices su configuración: es trabajo de Yara.

---

## 1. El proyecto en pocas líneas

Empresa simulada que ofrece a pymes y despachos una «oficina en la nube» alojada
en España (SaaS con Nextcloud) y, como producto ampliado, servidores virtuales
bajo demanda (IaaS). Argumento: RGPD y soberanía digital. Grupo: Eloy y Yara.

**Planes del SaaS:** básico (hasta 5 personas, 50 GB cada una), profesional
(6 a 15, 100 GB) y empresa (16 a 30, 200 GB). **IaaS:** S (1 vCPU, 2 GB, 40 GB),
M (2, 4, 80) y L (4, 8, 160).

---

## 2. El clúster que NO tienes (para que entiendas el código)

```
Equipo Linux de Eloy (VirtualBox)              PC con Windows (VirtualBox, 16 GB)
┌───────────────┐  ┌───────────────┐            ┌───────────────┐
│ pve1 .211     │  │ pve3 .213     │            │ pve2 .212     │
│ ct-nextcloud  │  │ ct-web        │            │ ct-zabbix     │
│ OPNsense (200)│  │ ct-servizos   │            │ PBS secundario│
│ PBS principal │  │ IaaS · PBS    │            └───────┬───────┘
└───────┬───────┘  └───────┬───────┘                    │
        └──── cable Ethernet (Ceph + troncal) ──────────┘
              pve1 ══ túnel VXLAN de la troncal ══ pve2
Wifi de casa 192.168.0.0/24 (nodos) · troncal VLAN por el cable, administración 192.168.56.0/24
Red de Ceph 10.30.0.0/24 (vmbr3, enp0s9; mismo cable): pve1 .11, pve2 .12, pve3 .13
```

> **castrocloud2:** esta es la versión nueva del proyecto, con Ceph. El
> repositorio `castrocloud` queda congelado tal cual estaba; todo cambio va aquí.

- **Proxmox VE 9.2**, 3 nodos iguales desde el 2026-12-06 (`pve2_servizos =
  true`): pve2, en un PC nuevo con Windows, tiene 8 GB, 4 núcleos y
  virtualización anidada, y lleva ct-zabbix. La HA puede mover cualquier
  servidor a cualquiera de los tres.
- **Troncal (vmbr1):** por el cable entre los dos PC (`troncal-polo-cable.sh`;
  el PC de Eloy es 192.168.56.1 en `eno1`, con la ruta a las VLANs fija). A pve2
  le llega por un **túnel VXLAN desde pve1** (`troncal-vxlan.sh`,
  `var.tunel_troncal`), porque el Realtek de Windows quita las etiquetas de
  VLAN. Si cae pve1, pve2 se queda sin troncal.
- **Servidores:** contenedores **LXC Debian 13** creados con Terraform
  (recreados limpios el 2026-12-11); dentro, paquetes de Debian instalados por
  Ansible **sin configurar**.

| Servidor | IP (VLAN) | Paquetes (apt, configuración de fábrica) |
|---|---|---|
| ct-nextcloud | 10.10.10.11 (VLAN 10) | Nginx, PHP 8.4-FPM con extensiones de Nextcloud, MariaDB |
| ct-web | 10.10.10.12 (VLAN 10) | Nginx, PHP 8.4-FPM, MariaDB |
| ct-servizos | 10.10.10.13 (VLAN 10) | OpenLDAP (`slapd`, instalado sin base de datos), LDAP Account Manager (Apache), Bind9 |
| ct-zabbix | 10.10.20.11 (VLAN 20) | Zabbix 7.0 de Debian (servidor y web), Nginx, PHP 8.4-FPM, MariaDB |
| Los 4 | — | `zabbix-agent2` de fábrica, `curl`, `unzip`, `nano`, `dnsutils` |

- Nextcloud y WordPress los descarga Yara (no tienen paquete adecuado).
- **NAT en los nodos:** la wifi no deja pasar MAC anidadas, así que el tráfico
  sale por el nodo (`scripts/configurar-nat.sh`). Solo cubre `10.99.0.0/30`
  (salida de OPNsense); los servidores salen por OPNsense.
- **Ceph (aplicado el 2026-12-03):** un OSD por nodo (`/dev/sdf`,
  puerto SATA 6), 3 monitores, gestores en los tres nodos, pool `ceph-datos`
  (size 3, min_size 2) como almacenamiento RBD; gestores en los tres nodos
  y lecturas en los tres OSD desde el 2026-12-06. Sustituye a la
  replicación ZFS; el pool ZFS `datos` se quitó el 2026-12-11 (todo en Ceph).
  Los 4 contenedores y OPNsense ya tienen el disco en `ceph-datos`. Los discos
  de Ceph de pve1 y pve3 están en el NVMe (`~/VirtualBox VMs/pveN/`), no en el
  disco USB: allí iban a 1 MB/s. El de pve2 se agrandó a 40 GB; los de pve1 y
  pve3 (32 GB, al 53 %) son ahora los que limitan la capacidad (~30 GB útiles).
- **Cable de Ceph:** si `cat /sys/class/net/eno1/speed` no da `1000`, Ceph va
  a 1 MB/s: revisar el cable (ya negoció 10 Mb/s una vez).
- **HA y copias:** HA con reglas de afinidad estrictas (una por nodo, los
  tres nodos) sobre Ceph; PBS en los 3 nodos (02:00 copia con `repeat_missed`,
  03:30 sincronización, ZFS RAID-Z1 en discos propios, fuera de Ceph a propósito).
- **Web publicada:** router (puerto público 58843) → pve1:8443 → OPNsense (10.99.0.2:8443, Destination NAT) → ct-web:443
  (`scripts/publicar-web.sh`). Desde el reset de OPNsense (2026-12-11) falta el
  Destination NAT, que lo pone Yara (guía, 8.1).
- **VPN de Yara:** WireGuard en el PC de Eloy (`scripts/vpn-wireguard.sh`,
  UDP 51820, red 10.99.100.0/24, NAT con la IP del PC). Llega a los nodos, a la
  LAN de OPNsense y a las VLANs. Claves y `yara.conf` en `vpn/` (fuera de git).
- **OPNsense:** reseteado a fábrica el 2026-12-11; lo configura Yara (guía, 3).

---

## 3. Mapa del código

### Terraform (`terraform/`): crea la infraestructura

Proveedor **bpg/proxmox 0.121** (`versions.tf`, `.terraform.lock.hcl`). Terraform
1.17. Usa recursos con nombres nuevos (`proxmox_download_file`,
`proxmox_haresource`, `proxmox_harule`,
`proxmox_network_linux_bridge`, `proxmox_storage_*`) y alguno clásico
(`proxmox_virtual_environment_container`, `proxmox_virtual_environment_vm`).

| Fichero | Qué define |
|---|---|
| `provider.tf` | Conexión con token de la API (`var.proxmox_api_token`, en `terraform.tfvars`, que no está aquí) |
| `variables.tf` | Todo lo configurable: `contedores` (nodo, vm_id, vlan, ip, ram, disco, nucleos), `vlans`, `ceph`, `opnsense`, `pbs`, `plantilla_lxc`… |
| `main.tf` | Plantilla LXC y los 4 contenedores (`servizo`), disco en `ceph-datos`, en `vmbr1` con su VLAN y pasarela `.1` de la VLAN |
| `ceph.tf` | Puente `vmbr3` (red de Ceph, puerto `enp0s9`) en los 3 nodos; Ceph en sí lo instala `configurar-ceph.sh` |
| `almacenamento.tf` | `locals` (`nodos`, `servizos`, `contedores`); ya sin ZFS |
| `alta-disponibilidade.tf` | Recursos de HA y reglas `preferir-pveN` (incluye OPNsense); sin replicación |
| `copias.tf` | Los PBS como almacenamiento del clúster y la tarea `copia-diaria` |
| `rede.tf` | Puentes `vmbr1` (troncal con VLANs, puerto `enp0s8`) y `vmbr2` (10.99.0.1/30, salida de OPNsense) |
| `opnsense.tf` | ISO de OPNsense 26.7, VM 200 con disco en Ceph y HA (`var.opnsense_instalado` quita el DVD) |
| `outputs.tf` | `inventario_ansible` (genera `ansible/inventario.ini`) |
| `terraform.tfvars.example` | Plantilla de los datos secretos |

### Ansible (`ansible/`): instala los paquetes

- `sitio.yml`: un solo play para los 4 servidores con dos roles: `comun`
  (zona horaria, `apt dist-upgrade`, utilidades y `zabbix-agent2`) y
  `paquetes` (instala la lista `paquetes` de `host_vars/<servidor>.yml`; a
  `slapd` le responde antes por debconf `slapd/no_configuration` para que quede
  sin base de datos).
- **No configura nada** ni genera contraseñas: los servicios quedan como los
  deja el paquete. `ansible/segredos/` ya no se usa (queda la del Docker antiguo).
- Colección: `community.general` (`requisitos.yml`).
- Idempotente: la segunda ejecución da `changed=0`.

### Scripts (`scripts/`)

| Script | Dónde corre | Notas |
|---|---|---|
| `crear-servidor-iaas.sh` | En un nodo (`ssh root@nodo 'bash -s' < script`) | Plantilla 900N desde Debian 13 cloud, clon ligado en `ceph-datos`, cloud-init; **ya en VLAN 30** (vmbr1, tag 30, IP 10.10.30.100-199) |
| `configurar-ceph.sh` | Cada nodo (pve1, pve3, pve2, en ese orden) | `pveceph`: instala, init, mon, mgr, OSD en `/dev/sdf`; el último nodo crea el pool `ceph-datos`; idempotente |
| `preparar-ceph-virtualbox.sh` / `.ps1` | Equipo Linux (pve1, pve3) / Windows (pve2) | Adaptador 3 en puente sobre el cable (virtio, `enp0s9`) y disco de Ceph en el puerto SATA 6 |
| `preparar-pve2-completo.ps1` | Windows (pve2, MV apagada) | 8 GB, 4 núcleos, virtualización anidada y adaptador 2 (troncal, `enp0s8`) en puente sobre el cable, promiscuo |
| `troncal-polo-cable.sh` | Equipo Linux (pve1 y pve3 **apagados**: en caliente VirtualBox no aplica bien el cambio) | Pasa el adaptador 2 de pve1 y pve3 de `vboxnet0` al cable, IP 192.168.56.1 del equipo en el cable con NetworkManager y `vboxnet0` a 192.168.57.1 sin DHCP; `--volver` |
| `troncal-vxlan.sh` | pve1 y pve2 (`REMOTO=` la IP de Ceph del otro) | Túnel `vxtroncal` (VXLAN 100) en `/etc/network/interfaces`, antes del `terraform apply` que lo pone como puerto de `vmbr1` |
| `publicar-web.sh` | pve1 y pve3 (y pve2 con la IP flotante) | nft: DNAT de un puerto a ct-web:443, masquerade para la red local, filtro del resto |
| `ip-flotante.sh` | Los tres nodos (**preparado, sin aplicar**: CAMBIOS-PENDENTES) | keepalived en unicast: la IP `192.168.0.210` va al nodo donde está OPNsense (MV 200); el router apuntará a ella |
| `configurar-nat.sh` | pve1 y pve3 | Tabla nft `castrocloud_nat` y servicio systemd |
| `configurar-pbs.sh`, `preparar-disco-externo.sh` | Nodos | Copias |
| `vpn-wireguard.sh` | PC de Eloy (sudo, `ENDPOINT=`) | WireGuard `castrocloud`, NAT nft, reglas de `ufw`; `vpn/yara.conf` para Yara; `--quitar` |
| `crear-nodo-proxmox.sh` / `.ps1`, `rede-laboratorio.sh` | Equipos anfitriones | Crear los nodos en VirtualBox |

### Otros

- `opnsense/LEEME.md`: instalación y configuración de OPNsense (en gallego).
- `documentos/`: el Word del proyecto y PDF de repaso (ver el apartado 7);
  `Guía de configuración dos servizos.md` (para Yara) y `blog/` (la entrada del
  Gantt exportada para volver a publicarla).
- Los scripts de servicios (`alta-cliente.sh`, `copia-mysql.sh`,
  `alta-editora-web.sh`, `novo-contrasinal-web.sh`, `informe-zabbix.py`,
  `probar-restauracion.sh`) y los roles de Docker se borraron el 2026-12-11:
  están en el historial de git si hacen falta.

---

## 4. Cómo comprobar los cambios sin el clúster

Hazlo siempre antes de cada commit:

```bash
# Terraform (no necesita el clúster ni los secretos)
cd terraform && terraform init -backend=false && terraform fmt -check -recursive && terraform validate

# Ansible: sintaxis, con el inventario de ejemplo
cd ansible && ansible-galaxy collection install -r requisitos.yml
ansible-playbook -i inventario.exemplo.ini sitio.yml --syntax-check

# Bash y Python
bash -n scripts/*.sh
shellcheck scripts/*.sh            # si está instalado
```

**Nunca** ejecutes aquí `terraform plan/apply`, `ansible-playbook` sin
`--syntax-check` ni los scripts contra IP reales: no hay clúster y fallarán.
Los bloques de configuración de la guía de Yara revísalos a mano con cuidado.

---

## 5. Cómo devolver el trabajo para aplicarlo en el PC de Eloy

1. Haz commits pequeños y claros (gallego, sin coautor) y súbelos.
2. **Anota en `CAMBIOS-PENDENTES.md`** (en la raíz) cada cambio que haya que
   aplicar en el clúster, con la orden exacta, el servidor y si corta algún
   servicio. Ejemplo:

   ```
   ## 2026-12-03 · Límite de subida en Nextcloud
   - Commit: abc1234
   - Aplicar: cd ansible && ansible-playbook sitio.yml --limit ct-nextcloud
   - Corte: ninguno (reinicia Nginx de Nextcloud)
   ```

3. Avisa en el chat de los cambios que **cortan servicio** (WordPress lo edita
   Yara desde fuera) o que **cambian IP o recrean recursos** en Terraform.
4. En el PC de Eloy, el Claude de allí hará `git pull`, leerá
   `CAMBIOS-PENDENTES.md`, lo aplicará en orden y vaciará las entradas aplicadas.

**Qué se aplica con qué:**

| Si cambias… | En el PC de Eloy se aplica con… |
|---|---|
| `terraform/*.tf` | `terraform plan` (revisar que no haya destroy inesperados) y `terraform apply`; si pve2 está apagado: `-refresh=false -target=RECURSO` |
| `ansible/**` | `ansible-playbook sitio.yml --limit SERVIDOR` |
| Script que corre en un nodo | `ssh root@NODO 'bash -s' < scripts/SCRIPT.sh` (Eloy escribe la contraseña) |
| `opnsense/LEEME.md` o la guía de Yara | Lo hace Yara a mano (no se automatiza) |

---

## 6. OPNsense y VLANs (aplicado el 2026-12-03)

| Red | Direcciones | Qué va |
|---|---|---|
| Administración (sin etiqueta) | 192.168.56.0/24 | OPNsense .2, PC de Eloy .1 |
| VLAN 10 Servizos | 10.10.10.0/24 | ct-nextcloud .11, ct-web .12, ct-servizos .13 |
| VLAN 20 Xestión | 10.10.20.0/24 | ct-zabbix .11 |
| VLAN 30 IaaS | 10.10.30.0/24 | Servidores de clientes .100-.199, aislados |
| Salida OPNsense | 10.99.0.0/30 | WAN .2, el nodo .1 hace NAT |

**En el clúster:** `vmbr1` y `vmbr2`; los 4 servidores en sus VLANs
(Terraform); NAT de los nodos solo para `10.99.0.0/30`; `publicar-web.sh` a
`10.99.0.2:8443`. **OPNsense está de fábrica desde el 2026-12-11**: la
configuración de antes (VLANs, alias, reglas, NAT) es la que describe
`opnsense/LEEME.md` y la guía de Yara (apartado 3).

**Web desde fuera** (2026-12-06): router → pve1:8443 → OPNsense (Destination NAT)
→ ct-web:443. Si la HA mueve OPNsense a pve3, cambiar el router a pve3.

El PC de Eloy llega a las VLANs con la ruta fija `10.10.0.0/16 via
192.168.56.2` (perfil `castrocloud-troncal` de NetworkManager).

---

## 7. El documento Word

- Fichero de trabajo: `documentos/CastroCloud - documento do proxecto.docx`.
  Es una **copia**: el original está en el PC de Eloy
  (`revisado/2026-11-22 - Documento con la maqueta…docx`). Si lo editas aquí,
  anótalo en `CAMBIOS-PENDENTES.md` para copiarlo de vuelta a esa ruta.
- **Redacción:** gallego, formal e impersonal. Datos de mercado o legales con
  fuente citada. Cifras inventadas: propuesta y aviso en el chat.
- **Formato:** mantener los estilos (`Heading2`-`Heading4`, `ListParagraph` con
  `numId 5`, tablas `TableGrid` con cabecera gris `F2F2F2`), **nada de
  resaltado** (ni amarillo ni turquesa), y al completar un apartado **quitar su
  bloque «Pendente»** (un párrafo en negrita «Pendente» seguido de viñetas con lo
  que falta). La forma fiable es editar `word/document.xml` con Python
  (zipfile) y comprobar que el XML sigue siendo válido.
- **Estado (2026-12-06):** todos los apartados redactados, con índice
  automático, A4, márgenes de 2,5 cm, Arial y gallego. Quedan como «Pendente»:
  centro y fecha de entrega (portada) y la relación con la FCT (apartado 1).
  Antes de entregar, borrar la «Guía de traballo». Las cifras estimadas del
  plan de empresa (apartado 7) están pendientes de aprobar por Eloy y Yara.
- Cifras ya aprobadas: 4.591 empresas objetivo en Galicia (INE DIRCE 2025),
  1 % del mercado ≈ 46 clientes, 50-200 GB por persona, tamaños S/M/L.

---

## 8. Errores que ya pasaron (no los repitas)

| Error | Lección |
|---|---|
| Bind SERVFAIL | Con doble NAT, DNSSEC falla: `dnssec-validation no` y `forward only` |
| Nextcloud «Trusted domain» | Añadir IP y nombre con `occ` |
| `nesting` en los LXC | El systemd de Debian 13 lo necesita aunque ya no haya Docker |
| `grep -q` con `pipefail` | Corta la tubería y da error: guardar la salida antes |
| Nginx detrás de redirección de puertos | `absolute_redirect off`, o redirige al puerto interno |
| `occ ldap:check-user` | No registra al usuario nuevo: usar `occ ldap:search` |
| Group folders | El campo es `mountPoint`, no `mount_point` |
| `__pycache__` en git | Está en `.gitignore` |
| Terraform con pve2 apagado | Falla al leer sus recursos: `-refresh=false -target=` |
| Tokens del PBS | Solo tienen los permisos que comparten con su usuario |
| Disco de contenedor de ZFS a Ceph | ZFS comprime y ext4 sobre RBD no: ct-web (2,4 GB en ZFS) se llenó al 100 % en 4 GB y Docker no arrancaba. Mirar `df` antes de mover y ampliar con `pct resize` (y `disco` en `variables.tf`) |
| OSD de Ceph en el disco USB | 1 MB/s y 300 ms de latencia: los discos de Ceph van en el NVMe |
| ISO de OPNsense en cada `plan` | La URL da el tamaño del `.bz2`: `overwrite = false` |
| LAN de OPNsense vuelve a `.101` | Queda un `dhclient` de la WAN de fábrica: reiniciar OPNsense tras cambiar IP en la consola |
| Tarjetas de VirtualBox en caliente | `controlvm nicN` puede dejar la tarjeta sin tráfico: cambiarlas con la MV apagada |
| VLANs a pve2 por el cable | El Realtek de Windows quita la etiqueta al recibir: túnel VXLAN desde pve1 |
| Virtualización anidada en Windows | Además de `bcdedit`, quitar VBS (`VirtualizationBasedSecurityStatus` = 0) |
| Apagar el clúster | El último nodo en quedarse solo se reinicia (vigilante de la HA), y pve1 tarda más porque apaga OPNsense: `ceph osd set noout`, apagar **primero pve1** y esperar a que esté apagado, y después pve2 y pve3 a la vez |
| Plantillas en pve2 | Su wifi va a 30 KB/s: copiarlas desde pve1 por el cable |
| Recrear contenedores con HA | Reemplazar a la vez contenedor, `proxmox_haresource` y `proxmox_harule` (`-replace`), o Proxmox no deja borrarlos |
| Contenedores recreados sin red | OPNsense guarda la MAC vieja en la ARP: un `ping` desde el contenedor a su pasarela la refresca |
| Copia perdida al arrancar (`repeat_missed`) | Bloquea los contenedores (`lock: backup`) y la HA no los arranca: `pct unlock` y `ha-manager set ... --state started` |

Las incidencias, para el profesor, se anotan en gallego en `documentos/Incidencias.md`.

---

## 9. Lo que no hay en este repositorio (y está bien)

`terraform/terraform.tfvars`, `terraform/*.tfstate`, `ansible/inventario.ini`,
`ansible/segredos/`, `altas/` y la clave SSH: están en el PC de Eloy y **no deben
llegar nunca aquí ni a GitHub**. Si Eloy te pide algo que los necesite (por
ejemplo, leer una contraseña), díselo y deja la tarea anotada para su PC.
