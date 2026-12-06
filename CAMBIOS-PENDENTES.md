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

## 2026-12-03 · Servidores nas VLANs detrás de OPNsense (aplicado; falta a web desde fóra)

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
  `pfctl -sr | grep 8443`) se existe a regra da WAN asociada, e en
  Interfaces → WAN que «Block private networks» e «Block bogon networks»
  estean desmarcados (se o asistente non se pasou, seguen marcados e
  `10.99.0.1` é privada: OPNsense descarta todo o que entra pola WAN). Ademais,
  `publicar-web.sh` está en pve3 e `vmbr2` é local de cada nodo: desde pve3,
  `10.99.0.2` non chega a OPNsense, que está en pve1. Solución proposta:
  executar `publicar-web.sh` tamén en pve1 e apuntar o porto do router a pve1
  (192.168.0.211), o nodo preferido de OPNsense. Ollo: se a HA move
  OPNsense a pve3, a web desde fóra cae ata que volva a pve1 (ou ata cambiar
  o router a pve3); por iso convén ter `publicar-web.sh` nos dous nodos.
- Nomes SERVIZOS, XESTION e IAAS en OPT1-3 (Interfaces → OPTn → Descrición).
- Copia da configuración a `ansible/segredos/opnsense-config.xml` (o 2026-12-03 aínda non estaba).
- Entrar en Nextcloud cun usuario do LDAP e mirar en Zabbix os catro en verde.
- A ruta do equipo (`sudo ip route add 10.10.0.0/16 via 192.168.56.2`) pérdese
  ao reiniciar.


## 2026-12-04 · pve2 a outro PC con Windows (Ryzen 5 7535HS, 16 GB)

**Feito o 2026-12-05 (pasos 1-6):** pve2 no PC novo, 3 nodos no clúster, 3 OSD
«up», `noout` quitado. Non tiña rede ata desactivar na Ethernet e na wifi
de Windows os filtros de Fortinet e reiniciar a MV (`documentos/Incidencias.md`).
**Falta:** paso 7 (sincronización do PBS ao día seguinte) e paso 8.

Móvese a MV tal cal (mesmos discos e MAC, polo tanto mesmas IP
`192.168.0.212` e `10.30.0.12`): o clúster, Ceph e o PBS secundario non
notan o cambio. Non reinstalar pve2.

- Commit: ningún (só operación).
- Antes de empezar: no PC novo, VirtualBox (a mesma versión que no vello) e
  unha tarxeta Ethernet para o cable de Ceph (se o portátil non ten porto
  RJ45, un adaptador USB de 1 Gb/s); espazo libre para o cartafol de pve2
  (`VBoxManage showvminfo pve2` mostra os discos; o de Ceph, dinámico, ocupa
  uns 17 GB).
- Corte: ningún nos servizos (pve1 e pve3 manteñen o quórum); pve2 fóra
  mentres se copia.
- Aplicar, en orde:
  1. En pve1: `ceph osd set noout`.
  2. PC vello: apagar pve2 (`VBoxManage controlvm pve2 acpipowerbutton`) e
     copiar ENTEIRO o cartafol `VirtualBox VMs\pve2` (`.vbox` e todos os
     `.vdi`; se algún disco está fóra do cartafol, tamén) ao PC novo. Copiar
     o cartafol, non exportar OVA (pode cambiar as MAC).
  3. PC novo (PowerShell; `VBoxManage` en `C:\Program Files\Oracle\VirtualBox\`):
     - `VBoxManage registervm "C:\...\VirtualBox VMs\pve2\pve2.vbox"`
     - `VBoxManage list bridgedifs` para ver os nomes das tarxetas e:
       `VBoxManage modifyvm pve2 --bridgeadapter1 "<wifi>" --bridgeadapter3 "<Ethernet>"`
     - Comprobar que as MAC non cambiaron: `VBoxManage showvminfo pve2 --machinereadable | findstr macaddress`.
  4. Cable de Ceph entre o PC novo e o equipo de Eloy. Arrancar:
     `VBoxManage startvm pve2 --type headless`.
  5. Comprobar desde pve1: `pvecm status` (3 nodos, quórum), `ping -c2 10.30.0.12`,
     `ceph -s` (3 OSD «up, in», HEALTH_OK tras uns minutos) e no equipo de
     Eloy `cat /sys/class/net/eno1/speed` = `1000`.
  6. En pve1: `ceph osd unset noout`.
  7. Ao día seguinte: na web do PBS de pve2, a sincronización das 03:30 feita.
  8. Ao rematar: borrar a MV do PC vello (`VBoxManage unregistervm pve2`, sen
     `--delete` ata comprobar todo) e cambiar nos documentos «PC con Windows»
     polo novo se fai falta (RAM e CPU de pve2 en `LEEMEYARA.md`).
- Opcional despois: o PC novo ten RAM e CPU de abondo para que pve2 deixe de
  ser só de quórum (8 GB e 4 núcleos, virtualización aniñada). Iso pide
  desactivar Hyper-V/VBS en Windows e cambiar as regras de HA en Terraform
  (`nodos_servizos`): é un cambio aparte.

## 2026-12-04 · pve2 como nodo completo (aplicado o 2026-12-06; borrar esta entrada ao lela)

- pve2: 8 GB, 4 núcleos, virtualización aniñada (`svm` = 4, tras quitar VBS
  en Windows), xestor de Ceph e lecturas no seu OSD, `pve2_servizos = true`,
  ct-zabbix nel, NAT para OPNsense.
- Troncal polo cable (`troncal-polo-cable.sh`), cos nodos APAGADOS: en quente
  VirtualBox non o aplica ben.
- **Cambio sobre o plan:** o controlador Realtek do PC novo quita as etiquetas
  de VLAN ao recibir, así que as VLANs chegan a pve2 por un túnel VXLAN desde
  pve1 pola rede de Ceph (`scripts/troncal-vxlan.sh`, `var.tunel_troncal`).
  Se cae pve1, pve2 queda sen troncal ata que volva.
- A plantilla de Debian de pve2 copiouse desde pve1 polo cable (a wifi de pve2
  ía a 30 KB/s) e importouse no estado de Terraform.
- Comprobado: os catro servizos e o DNS responden; Ceph HEALTH_OK con 3 mgr;
  proba de HA (`node-maintenance` en pve2): ct-zabbix sae en 46 s e volve en
  57 s.
- Falta: `LEEMEYARA.md` (apartado 2: pve2 con servizos, túnel e debuxo), a
  guía (apartados 0, 1, 7 e 8) e o Word.
