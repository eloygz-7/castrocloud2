# Cambios pendientes de aplicar no clúster

Cada cambio feito sen acceso ao clúster anótase aquí, en orde, coa orde exacta
para aplicalo no equipo de Eloy. Unha vez aplicado e comprobado, bórrase a súa
entrada. Ver `LEEMEYARA.md`, apartado 5.

<!-- Modelo:
## AAAA-MM-DD · Título curto
- Commit: abc1234
- Aplicar: cd ansible && ansible-playbook sitio.yml --limit ct-web
- Corte: ningún / uns minutos en WordPress (avisar a Yara)
-->

## 2026-12-03 · Ceph en vez da replicación de ZFS

- Commit: b27e8d2
- Antes de empezar: un cable Ethernet entre o equipo de Eloy e o PC con
  Windows; uns 2 GB de RAM libres en cada nodo (mon, mgr e OSD); a copia do
  PBS da noite anterior comprobada.
- Corte: **todo o clúster** mentres se apagan os nodos (paso 1) e uns minutos
  por contedor ao mover o disco (paso 5). Avisar a Yara antes.
- Aplicar, en orde:
  1. Hardware (MV apagadas):
     - Equipo de Eloy: `VBoxManage controlvm pve1 acpipowerbutton` e o mesmo con pve3; despois `./scripts/preparar-ceph-virtualbox.sh` (cable en `eno1`; se non, `IFACE_CEPH=...`).
     - PC con Windows: apagar pve2 e `powershell -ExecutionPolicy Bypass -File .\scripts\preparar-ceph-virtualbox.ps1 -Adaptador "Ethernet"`.
     - Arrancar os tres nodos (o disco externo, conectado antes).
  2. Rede de Ceph: `cd terraform && terraform apply -target=proxmox_network_linux_bridge.ceph`. Comprobar desde pve1: `ping -c2 10.30.0.12` e `ping -c2 10.30.0.13`.
  3. Ceph, nun nodo cada vez e nesta orde:
     `ssh root@192.168.0.211 'bash -s' < scripts/configurar-ceph.sh`, despois `192.168.0.213` e por último `192.168.0.212`.
     Ao rematar: `ceph -s` con 3 mon e 3 OSD «up, in», e `pvesm status` con `ceph-datos` activo.
  4. Quitar a replicación (en pve1):
     `for j in 211-0 212-0 213-0 214-0 200-0; do pvesr delete $j; done`, esperar a que `pvesr list` quede baleiro e
     `cd terraform && terraform state rm proxmox_replication.contedores proxmox_replication.opnsense`.
  5. Mover os discos a Ceph, no nodo onde estea cada servidor (`ha-manager status`):
     - Contedores (paran uns minutos), para cada ID 211, 212, 213 e 214:
       `ha-manager set ct:ID --state stopped; while pct status ID | grep -q running; do sleep 2; done; pct move-volume ID rootfs ceph-datos --delete 1; ha-manager set ct:ID --state started`
     - OPNsense, en quente: `qm disk move 200 scsi0 ceph-datos --delete 1`
     - Servidores IaaS (ID 301-399, se os hai; `qm list`), en quente:
       `qm disk move ID scsi0 ceph-datos --delete 1` (copia o disco enteiro e
       deixa de depender da plantilla) e o disco de cloud-init:
       `qm set ID --delete ide2 && qm set ID --ide2 ceph-datos:cloudinit`.
       Despois borrar a plantilla vella de cada nodo (`qm destroy 9001` en pve1,
       `qm destroy 9003` en pve3): `crear-servidor-iaas.sh` créaa de novo en
       Ceph a próxima vez.
  6. `terraform plan`: **ningún destroy nin «must be replaced»**. Se algún contedor aparece para substituír, revisar antes de seguir.
     O plan tamén mostrará os contedores cambiando de IP e de VLAN: iso é a entrada seguinte (VLANs). **Aquí non se fai `terraform apply`**: Ceph xa queda feito cos pasos anteriores, e un apply agora pasaría os servidores ás VLANs antes de ter OPNsense listo.
  7. Comprobar a HA: `ha-manager migrate ct:212 pve1` (debe moverse sen copiar o disco) e volver con `ha-manager migrate ct:212 pve3`.

## 2026-12-03 · Servidores nas VLANs detrás de OPNsense

Rematar o traballo a medias de `LEEMEYARA.md`, apartado 6. Os pasos de detalle
están en `opnsense/LEEME.md` (apartados 3 a 7).

- Commit: o código xa está (IP das VLANs en `terraform/variables.tf`).
- Antes de empezar: **Ceph aplicado** (entrada anterior). Desde castrocloud2,
  un `terraform apply` sen Ceph recrearía os contedores.
- Corte: os catro servidores, desde o `terraform apply` (paso 4) ata que remata
  Ansible (paso 5), uns 15-30 min; a web desde fóra, ata o paso 7. Avisar a Yara.
- Aplicar, en orde:
  1. OPNsense, na consola da MV 200 (web de Proxmox): opción 1, VLANs 10, 20 e 30 sobre `vtnet1` (WAN `vtnet0`, LAN `vtnet1`, OPT1-3 = `vlan010`, `vlan020`, `vlan030`); opción 2, IP fixas: WAN `10.99.0.2/30` (pasarela `10.99.0.1`), LAN `192.168.56.2/24`, OPT1 `10.10.10.1/24`, OPT2 `10.10.20.1/24`, OPT3 `10.10.30.1/24`.
  2. Ruta no equipo de Eloy: `sudo ip route add 10.10.0.0/16 via 192.168.56.2` (pérdese ao reiniciar). Comprobar: `ping -c2 192.168.56.2`.
  3. Web de OPNsense (`https://192.168.56.2`): asistente (desmarcar «Block private networks» e «Block bogon networks» na WAN), renomear OPT1-3 a SERVIZOS, XESTION e IAAS, alias `REDES_INTERNAS` e as regras da táboa de `opnsense/LEEME.md`, apartado 4.
  4. `cd terraform && terraform plan`: só cambios no sitio nos contedores (IP, VLAN, pasarela), **ningún destroy nin «must be replaced»**. Despois `terraform apply`.
  5. Ansible coas IP novas (DNS, LDAP de Nextcloud, Zabbix, enderezo de WordPress):
     `terraform output -raw inventario_ansible > ../ansible/inventario.ini && cd ../ansible && ansible servidores -m ping && ansible-playbook sitio.yml`
  6. Comprobar: `ping -c2 10.10.10.12`; `dig @10.10.10.13 nextcloud.castrocloud.lan`; entrar en `http://10.10.10.11` (Nextcloud cun usuario do LDAP), `http://10.10.10.12` (WordPress) e `http://10.10.20.11` (Zabbix, cos catro servidores en verde).
  7. Web desde fóra a través de OPNsense:
     `ssh root@192.168.0.213 'bash -s' < scripts/publicar-web.sh` (agora, por defecto, a `10.99.0.2:8443`) e en OPNsense o Port Forward WAN TCP 8443 → `10.10.10.12:443` (`opnsense/LEEME.md`, apartado 7). Comprobar desde fóra (datos móbiles) que a web abre.
  8. NAT dos nodos só para OPNsense (quita a rede vella dos servidores na wifi):
     `ssh root@192.168.0.211 'bash -s' < scripts/configurar-nat.sh` e o mesmo en `192.168.0.213`.
  9. Copia da configuración de OPNsense: System → Configuration → Backups → Download, a `ansible/segredos/opnsense-config.xml`.
  10. Ao rematar: en `LEEMEYARA.md`, apartado 6, o traballo xa non está a medias (as IP por defecto dos scripts pasan a ser as boas); e no apartado 2, as IP actuais dos servidores son as das VLANs.

## 2026-12-03 · Scripts ao día (IP das VLANs, Ceph, proba de restauración)

- Commit: cc6e9a3
- Corte: ningún.
- Aplicar:
  - Se `probar-restauracion.sh` está copiado nos nodos (ou en cron), volver a
    copialo: agora proba por defecto o contedor 212 (antes 201, que xa non existe).
  - Nada máis: os outros scripts lánzanse desde o equipo de Eloy e collen o
    cambio ao facer `git pull`.
- Ollo: `publicar-web.sh`, `alta-editora-web.sh` e `novo-contrasinal-web.sh`
  usan agora por defecto as IP das VLANs. Mentres os servidores sigan na wifi,
  lanzalos coas variables de `LEEMEYARA.md`, apartado 6. **Non relanzar
  `publicar-web.sh` sen `DESTINO=192.168.0.232 PORTO_DESTINO=443`.**
