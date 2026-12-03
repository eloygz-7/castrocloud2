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
  6. `terraform plan`: só cambios no sitio (descricións), **ningún destroy nin «must be replaced»**. Se algún contedor aparece para substituír, non aplicar e revisar. Despois `terraform apply`.
  7. Comprobar a HA: `ha-manager migrate ct:212 pve1` (debe moverse sen copiar o disco) e volver con `ha-manager migrate ct:212 pve3`.

## 2026-12-03 · Scripts ao día (IP das VLANs, Ceph, proba de restauración)

- Commit: (o deste cambio)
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
