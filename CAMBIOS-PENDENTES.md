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

## 2026-12-03 · Rematar Ceph (o grosso xa está aplicado)

Ceph aplicado o 2026-12-03: 3 mon, 3 OSD, `ceph-datos` activo, replicación de
ZFS quitada (tamén do estado de Terraform), os 4 contedores e OPNsense con
disco en Ceph. Os discos de Ceph de pve1 e pve3 pasaron ao NVMe.

- Commit: o deste día (`preparar-ceph-virtualbox.sh` crea o disco de Ceph no
  disco interno, non no USB).
- Corte: ningún, agás a proba de HA (uns segundos por contedor).
- Falta, en orde:
  1. Borrar a plantilla vella de IaaS (en ZFS; ningún servidor depende dela):
     `ssh root@192.168.0.213 'qm destroy 9003 --purge'`. `crear-servidor-iaas.sh`
     créaa de novo en Ceph a próxima vez.
  2. Proba de HA. A migración manual a pve1 non se permite (as regras
     `preferir-pveN` son estritas e prefiren pve3), así que se proba co modo
     mantemento, que move os tres contedores de pve3 a pve1 sen copiar o disco:
     `ssh root@192.168.0.211 'ha-manager crm-command node-maintenance enable pve3'`,
     comprobar con `ha-manager status` que 212, 213 e 214 están en pve1, e
     volver con `ha-manager crm-command node-maintenance disable pve3`.
  3. Recomendado: agrandar o disco de Ceph de pve2 (24 GB, ao 69 %; Ceph avisa
     ao 85 % e deixa de escribir ao 95 %). Con pve2 apagado, en Windows:
     `VBoxManage modifymedium disk "<cartafol>\pve2\pve2-ceph.vdi" --resize 40960`;
     ao arrancar, en pve2 (o OSD vai en LVM sobre /dev/sdf):
     `pvresize /dev/sdf && lvextend -l +100%FREE $(lvs --noheadings -o lv_path $(pvs --noheadings -o vg_name /dev/sdf))`,
     despois `systemctl stop ceph-osd@2 && ceph-bluestore-tool bluefs-bdev-expand --path /var/lib/ceph/osd/ceph-2 && systemctl start ceph-osd@2`
     e comprobar con `ceph osd df`.

## 2026-12-03 · Servidores nas VLANs detrás de OPNsense

Rematar o traballo a medias de `LEEMEYARA.md`, apartado 6. Os pasos de detalle
están en `opnsense/LEEME.md` (apartados 3 a 7).

- Commit: o código xa está (IP das VLANs en `terraform/variables.tf`).
- Antes de empezar: Ceph xa está aplicado (2026-12-03). O `terraform plan`
  dese día deu só cambios no sitio nos contedores, HA de OPNsense e volver
  baixar a ISO de OPNsense (non toca a MV).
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
- Aplicar: nada (comprobado o 2026-12-03: `probar-restauracion.sh` non está
  copiado en ningún nodo; os outros scripts lánzanse desde o equipo de Eloy).
- Ollo: `publicar-web.sh`, `alta-editora-web.sh` e `novo-contrasinal-web.sh`
  usan agora por defecto as IP das VLANs. Mentres os servidores sigan na wifi,
  lanzalos coas variables de `LEEMEYARA.md`, apartado 6. **Non relanzar
  `publicar-web.sh` sen `DESTINO=192.168.0.232 PORTO_DESTINO=443`.**
