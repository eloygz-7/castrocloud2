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
  existentes. Todo el software es gratuito. Python, poco: hay un único script
  (`scripts/informe-zabbix.py`). Se prefieren servicios conocidos.
- **Requisitos del profesor:** Docker, scripts en Bash, hipervisor de tipo 1
  (Proxmox VE), Terraform (sustituyó a Vagrant), diagrama de Gantt en el blog
  de WordPress. Sin correo electrónico (se quitó en la tutoría de noviembre).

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
- **Servidores:** contenedores **LXC Debian 13** creados con Terraform; dentro,
  cada servicio en **Docker Compose** en `/opt/castrocloud/<servizo>/`.

| Servidor | IP antigua (wifi) | IP actual (VLAN) | Docker |
|---|---|---|---|
| ct-nextcloud | 192.168.0.231 | 10.10.10.11 (VLAN 10) | Nginx, Nextcloud 32-fpm, cron, MySQL 8.4 |
| ct-web | 192.168.0.232 | 10.10.10.12 (VLAN 10) | Nginx (80 y 443), WordPress php8.3-fpm, MySQL, WP-CLI |
| ct-servizos | 192.168.0.233 | 10.10.10.13 (VLAN 10) | lldap (17170 web, 3890 LDAP), Bind9 (53) |
| ct-zabbix | 192.168.0.234 | 10.10.20.11 (VLAN 20) | Zabbix 7.0 server y web, MySQL |

- **Los servidores están en las VLANs desde el 2026-12-03** (apartado 6). Las
  IP de la wifi ya no existen.
- **NAT en los nodos:** la wifi no deja pasar MAC anidadas, así que el tráfico
  sale por el nodo (`scripts/configurar-nat.sh`). Solo cubre `10.99.0.0/30`
  (salida de OPNsense); los servidores salen por OPNsense.
- **Ceph (aplicado el 2026-12-03):** un OSD por nodo (`/dev/sdf`,
  puerto SATA 6), 3 monitores, gestores en los tres nodos, pool `ceph-datos`
  (size 3, min_size 2) como almacenamiento RBD; gestores en los tres nodos
  y lecturas en los tres OSD desde el 2026-12-06. Sustituye a la
  replicación ZFS: el pool ZFS `datos` queda libre (pruebas de restauración).
  Los 4 contenedores y OPNsense ya tienen el disco en `ceph-datos`. Los discos
  de Ceph de pve1 y pve3 están en el NVMe (`~/VirtualBox VMs/pveN/`), no en el
  disco USB: allí iban a 1 MB/s. El de pve2 se agrandó a 40 GB; los de pve1 y
  pve3 (32 GB, al 53 %) son ahora los que limitan la capacidad (~30 GB útiles).
- **Cable de Ceph:** si `cat /sys/class/net/eno1/speed` no da `1000`, Ceph va
  a 1 MB/s: revisar el cable (ya negoció 10 Mb/s una vez).
- **HA y copias:** HA con reglas de afinidad estrictas (una por nodo, los
  tres nodos) sobre Ceph; PBS en los 3 nodos (02:00 copia, 03:30 sincronización, RAID-Z1);
  `copia-mysql.sh` a las 01:30; informe de Zabbix a las 07:00.
- **Web publicada:** router (puerto público 58843) → pve1:8443 → OPNsense (10.99.0.2:8443, Destination NAT) → ct-web:443
  (`scripts/publicar-web.sh`). Cuentas de WordPress: `admin` y `yara` (editora).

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
| `almacenamento.tf` | `locals` (`nodos`, `servizos`), pool ZFS `datos` en los 3 nodos y almacenamiento `zfs-datos` (ya sin servidores) |
| `alta-disponibilidade.tf` | Recursos de HA y reglas `preferir-pveN` (incluye OPNsense); sin replicación |
| `copias.tf` | Los PBS como almacenamiento del clúster y la tarea `copia-diaria` |
| `rede.tf` | Puentes `vmbr1` (troncal con VLANs, puerto `enp0s8`) y `vmbr2` (10.99.0.1/30, salida de OPNsense) |
| `opnsense.tf` | ISO de OPNsense 26.7, VM 200 con disco en Ceph y HA (`var.opnsense_instalado` quita el DVD) |
| `outputs.tf` | `inventario_ansible` (genera `ansible/inventario.ini`) |
| `terraform.tfvars.example` | Plantilla de los datos secretos |

### Ansible (`ansible/`): configura los servidores

- `sitio.yml`: un play por servidor. `group_vars/all.yml`: dominio
  `castrocloud.lan`, `redes_internas`, versiones fijas de las imágenes Docker,
  ajustes de MySQL para poca RAM y **contraseñas con el lookup `password`**
  (se generan la primera vez en `ansible/segredos/`, que no está en git).
- Las IP de los servidores salen del inventario (`hostvars[...].ansible_host`):
  `ip_servizos`, `ip_nextcloud`, `ip_web`, `ip_zabbix`.
- Colecciones: `community.docker` y `community.general` (`requisitos.yml`).

| Rol | Servidor | Puntos clave |
|---|---|---|
| `comun` | todos | Docker CE del repo oficial; zabbix-agent2 con `HostMetadata=castrocloud` |
| `servizos` | ct-servizos | lldap y Bind9; `named.conf.j2` con `forward only; dnssec-validation no;` (por el doble NAT) |
| `nextcloud` | ct-nextcloud | `occ` configura `trusted_domains` (IP y nombre) y el LDAP contra lldap |
| `wordpress` | ct-web | WP-CLI instala en gl_ES; certificado propio con `openssl`; `nginx.conf` con dos `server` (80 y 443), `absolute_redirect off`, `limit_req` en `wp-login.php`, XML-RPC cerrado; `WORDPRESS_CONFIG_EXTRA` (WP_HOME según el host, `DISALLOW_FILE_EDIT`) |
| `zabbix` | ct-zabbix | API: contraseña, acción de autorregistro con plantillas, host de fábrica desactivado, macro de carga |
| `copias_mysql` | los 3 con MySQL | `copia-mysql.sh` en `/usr/local/sbin` y cron 01:30 |
| `informe` | ct-zabbix | `informe-zabbix.py` y su `.ini`, cron 07:00 |

**Patrones que hay que mantener:** idempotencia (`creates:`, `changed_when`,
comprobar antes de crear), `no_log: true` donde haya contraseñas, `$$` para
escapar `$` en los Compose (Docker interpola `$`), comentarios en gallego.

### Scripts (`scripts/`)

| Script | Dónde corre | Notas |
|---|---|---|
| `alta-cliente.sh` | Equipo de admin | lldap por GraphQL (curl, jq), contraseña con `lldap_set_password` por SSH, Nextcloud con `occ` por SSH; CSV en `altas/` |
| `crear-servidor-iaas.sh` | En un nodo (`ssh root@nodo 'bash -s' < script`) | Plantilla 900N desde Debian 13 cloud, clon ligado en `ceph-datos`, cloud-init; **ya en VLAN 30** (vmbr1, tag 30, IP 10.10.30.100-199) |
| `configurar-ceph.sh` | Cada nodo (pve1, pve3, pve2, en ese orden) | `pveceph`: instala, init, mon, mgr, OSD en `/dev/sdf`; el último nodo crea el pool `ceph-datos`; idempotente |
| `preparar-ceph-virtualbox.sh` / `.ps1` | Equipo Linux (pve1, pve3) / Windows (pve2) | Adaptador 3 en puente sobre el cable (virtio, `enp0s9`) y disco de Ceph en el puerto SATA 6 |
| `preparar-pve2-completo.ps1` | Windows (pve2, MV apagada) | 8 GB, 4 núcleos, virtualización anidada y adaptador 2 (troncal, `enp0s8`) en puente sobre el cable, promiscuo |
| `troncal-polo-cable.sh` | Equipo Linux (pve1 y pve3 **apagados**: en caliente VirtualBox no aplica bien el cambio) | Pasa el adaptador 2 de pve1 y pve3 de `vboxnet0` al cable, IP 192.168.56.1 del equipo en el cable con NetworkManager y `vboxnet0` a 192.168.57.1 sin DHCP; `--volver` |
| `troncal-vxlan.sh` | pve1 y pve2 (`REMOTO=` la IP de Ceph del otro) | Túnel `vxtroncal` (VXLAN 100) en `/etc/network/interfaces`, antes del `terraform apply` que lo pone como puerto de `vmbr1` |
| `copia-mysql.sh` | Cada servidor (cron) | Captura la salida antes de `grep -q` (por `pipefail`) |
| `informe-zabbix.py` | ct-zabbix | Solo biblioteca estándar; claves `system.cpu.util`, `vm.memory.util`, `vfs.fs.dependent.size[/,pused]` |
| `publicar-web.sh` | pve1 y pve3 (y pve2 con la IP flotante) | nft: DNAT de un puerto a ct-web:443, masquerade para la red local, filtro del resto |
| `ip-flotante.sh` | Los tres nodos (**preparado, sin aplicar**: CAMBIOS-PENDENTES) | keepalived en unicast: la IP `192.168.0.210` va al nodo donde está OPNsense (MV 200); el router apuntará a ella |
| `configurar-nat.sh` | pve1 y pve3 | Tabla nft `castrocloud_nat` y servicio systemd |
| `alta-editora-web.sh`, `novo-contrasinal-web.sh` | Equipo de admin | WP-CLI por SSH; la contraseña solo se muestra |
| `configurar-pbs.sh`, `probar-restauracion.sh`, `preparar-disco-externo.sh` | Nodos | Copias |
| `crear-nodo-proxmox.sh` / `.ps1`, `rede-laboratorio.sh` | Equipos anfitriones | Crear los nodos en VirtualBox |

### Otros

- `opnsense/LEEME.md`: instalación y configuración de OPNsense (en gallego).
- `documentos/`: el Word del proyecto y PDF de repaso (ver el apartado 7).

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
python3 -m py_compile scripts/informe-zabbix.py
```

**Nunca** ejecutes aquí `terraform plan/apply`, `ansible-playbook` sin
`--syntax-check` ni los scripts contra IP reales: no hay clúster y fallarán.
Las plantillas Jinja (`*.j2`) y el `nginx.conf` revísalos a mano con cuidado:
el `--syntax-check` no las renderiza.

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
| Script que instala Ansible (`copia-mysql.sh`, `informe-zabbix.py`) | Volver a lanzar su rol |
| Script que corre en un nodo | `ssh root@NODO 'bash -s' < scripts/SCRIPT.sh` (Eloy escribe la contraseña) |
| `opnsense/LEEME.md` | Lo hace Eloy a mano en la consola o la web de OPNsense |

---

## 6. OPNsense y VLANs (aplicado el 2026-12-03)

| Red | Direcciones | Qué va |
|---|---|---|
| Administración (sin etiqueta) | 192.168.56.0/24 | OPNsense .2, PC de Eloy .1 |
| VLAN 10 Servizos | 10.10.10.0/24 | ct-nextcloud .11, ct-web .12, ct-servizos .13 |
| VLAN 20 Xestión | 10.10.20.0/24 | ct-zabbix .11 |
| VLAN 30 IaaS | 10.10.30.0/24 | Servidores de clientes .100-.199, aislados |
| Salida OPNsense | 10.99.0.0/30 | WAN .2, el nodo .1 hace NAT |

**Aplicado en el clúster:** `vmbr1` y `vmbr2`, OPNsense con VLANs 10, 20 y 30
(`vlan01-03` sobre `vtnet1`), alias y reglas; los 4 servidores en sus VLANs
(Terraform + Ansible); NAT de los nodos solo para `10.99.0.0/30`;
`publicar-web.sh` a `10.99.0.2:8443`. Las IP por defecto de los scripts ya son
las buenas.

**Web desde fuera** (2026-12-06): router → pve1:8443 → OPNsense (Destination NAT)
→ ct-web:443. Si la HA mueve OPNsense a pve3, cambiar el router a pve3.

El PC de Eloy llega a las VLANs con `sudo ip route add 10.10.0.0/16 via
192.168.56.2` (se pierde al reiniciar).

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
| `keyctl` con token | Solo root puede: Docker va solo con `nesting` |
| 256 MB en ct-servizos | Docker no se instala: mínimo 512 MB |
| `grep -q` con `pipefail` | Corta la tubería y da error: guardar la salida antes |
| Nginx detrás de redirección de puertos | `absolute_redirect off`, o redirige al puerto interno |
| `occ ldap:check-user` | No registra al usuario nuevo: usar `occ ldap:search` |
| Group folders | El campo es `mountPoint`, no `mount_point` |
| `__pycache__` en git | Está en `.gitignore` |
| Terraform con pve2 apagado | Falla al leer su ZFS: `-refresh=false -target=` |
| Tokens del PBS | Solo tienen los permisos que comparten con su usuario |
| Disco de contenedor de ZFS a Ceph | ZFS comprime y ext4 sobre RBD no: ct-web (2,4 GB en ZFS) se llenó al 100 % en 4 GB y Docker no arrancaba. Mirar `df` antes de mover y ampliar con `pct resize` (y `disco` en `variables.tf`) |
| OSD de Ceph en el disco USB | 1 MB/s y 300 ms de latencia: los discos de Ceph van en el NVMe |
| ISO de OPNsense en cada `plan` | La URL da el tamaño del `.bz2`: `overwrite = false` |
| LAN de OPNsense vuelve a `.101` | Queda un `dhclient` de la WAN de fábrica: reiniciar OPNsense tras cambiar IP en la consola |
| Tarjetas de VirtualBox en caliente | `controlvm nicN` puede dejar la tarjeta sin tráfico: cambiarlas con la MV apagada |
| VLANs a pve2 por el cable | El Realtek de Windows quita la etiqueta al recibir: túnel VXLAN desde pve1 |
| Virtualización anidada en Windows | Además de `bcdedit`, quitar VBS (`VirtualizationBasedSecurityStatus` = 0) |
| Apagar el clúster | El último nodo en quedarse solo se reinicia (vigilante de la HA): `ceph osd set noout` y apagar los tres a la vez |
| Plantillas en pve2 | Su wifi va a 30 KB/s: copiarlas desde pve1 por el cable |

Las incidencias, para el profesor, se anotan en gallego en `documentos/Incidencias.md`.

---

## 9. Lo que no hay en este repositorio (y está bien)

`terraform/terraform.tfvars`, `terraform/*.tfstate`, `ansible/inventario.ini`,
`ansible/segredos/`, `altas/` y la clave SSH: están en el PC de Eloy y **no deben
llegar nunca aquí ni a GitHub**. Si Eloy te pide algo que los necesite (por
ejemplo, leer una contraseña), díselo y deja la tarea anotada para su PC.
