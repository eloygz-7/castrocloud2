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

## 2026-12-03 · Ceph (aplicado e comprobado; borrar esta entrada ao lela)

Ceph aplicado o 2026-12-03: 3 mon, 3 OSD, `ceph-datos` activo, replicación de
ZFS quitada (tamén do estado de Terraform), os 4 contedores e OPNsense con
disco en Ceph. Os discos de Ceph de pve1 e pve3 pasaron ao NVMe. Plantilla
vella de IaaS (9003) borrada. Proba de HA feita: co modo mantemento en
pve3 (`ha-manager crm-command node-maintenance enable pve3`), os tres
contedores pasaron a pve1 en 45 s sen copiar o disco e volveron en 55 s ao
quitalo; os servizos respondían en pve1. (A migración manual a pve1 non se
permite: as regras `preferir-pveN` son estritas.)

- Commit: o deste día (`preparar-ceph-virtualbox.sh` crea o disco de Ceph no
  disco interno, non no USB).
- Corte: ningún.
- Falta: nada.
- Disco de Ceph de pve2 agrandado de 24 a 40 GB (`modifymedium --resize`,
  `pvresize`, `lvextend`, `ceph-bluestore-tool bluefs-bdev-expand` e
  `ceph osd crush reweight osd.2 0.039`): pasou do 69 % ao 40 %. Agora limitan
  pve1 e pve3 (32 GB, ao 53 %); `ceph-datos` ten uns 30 GB útiles, ao 52 %.

## 2026-12-03 · Servidores nas VLANs detrás de OPNsense (aplicado; borrar esta entrada ao lela)

Aplicado o 2026-12-03 seguindo `opnsense/LEEME.md`:

- OPNsense: VLANs 10, 20 e 30 sobre `vtnet1` (`vlan01-03`), OPT1-3 con
  `10.10.10.1`, `10.10.20.1` e `10.10.30.1`, alias `REDES_INTERNAS` e as 6
  regras. As IP de OPT1-3 puxéronse desde a consola e houbo que reiniciar
  (ver `documentos/Incidencias.md`).
- `terraform apply` (1 engadido, 6 cambiados, 0 destruídos) e
  `ansible-playbook sitio.yml` sen fallos.
- Comprobado: ping a `10.10.10.12`; `dig @10.10.10.13 nextcloud.castrocloud.lan`
  dá `10.10.10.11`; Nextcloud (302), WordPress (200) e Zabbix (200) nas IP
  novas; Zabbix chega ao porto 10050 dos catro; os servidores saen a Internet.
- `publicar-web.sh` en pve3 (agora a `10.99.0.2:8443`) e `configurar-nat.sh`
  en pve1 e pve3 (NAT só para `10.99.0.0/30`).

Falta (a man, na web de OPNsense):
- **A web non se ve desde fóra.** O Port Forward WAN TCP 8443 →
  `10.10.10.12:443` xa está creado, pero `curl -k https://10.99.0.2:8443` desde
  pve1 non responde: mirar na consola (`pfctl -s nat | grep 8443`,
  `pfctl -sr | grep 8443`) se existe a regra da WAN asociada. Ademais,
  `publicar-web.sh` está en pve3 e `vmbr2` é local de cada nodo: desde pve3,
  `10.99.0.2` non chega a OPNsense, que está en pve1. Solución proposta:
  executar `publicar-web.sh` tamén en pve1 e apuntar o porto do router a pve1
  (192.168.0.211), o nodo preferido de OPNsense.
- Nomes SERVIZOS, XESTION e IAAS en OPT1-3 (Interfaces → OPTn → Descrición).
- Copia da configuración a `ansible/segredos/opnsense-config.xml` (o 2026-12-03 aínda non estaba).
- Entrar en Nextcloud cun usuario do LDAP e mirar en Zabbix os catro en verde.
- A ruta do equipo (`sudo ip route add 10.10.0.0/16 via 192.168.56.2`) pérdese
  ao reiniciar.

## 2026-12-03 · Scripts ao día (IP das VLANs, Ceph, proba de restauración)

- Commit: cc6e9a3
- Corte: ningún.
- Aplicar: nada (comprobado o 2026-12-03: `probar-restauracion.sh` non está
  copiado en ningún nodo; os outros scripts lánzanse desde o equipo de Eloy).
- Ollo: `publicar-web.sh`, `alta-editora-web.sh` e `novo-contrasinal-web.sh`
  usan agora por defecto as IP das VLANs. Mentres os servidores sigan na wifi,
  lanzalos coas variables de `LEEMEYARA.md`, apartado 6. **Non relanzar
  `publicar-web.sh` sen `DESTINO=192.168.0.232 PORTO_DESTINO=443`.**
