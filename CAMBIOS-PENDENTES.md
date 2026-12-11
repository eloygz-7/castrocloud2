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

## 2026-12-03 · Web desde fóra a través de OPNsense (aplicado o 2026-12-06; borrar esta entrada ao lela)

O resto das VLANs xa está aplicado e comprobado (2026-12-03). O 2026-12-06:

- OPNsense: Destination NAT WAN TCP 8443 → `10.10.10.12:443` coa regra da
  WAN («Firewall rule: Permitir»). Non existía: o intento anterior non se
  gardou, e quedara outra regra que redirixía todo o TCP da WAN a ct-web
  (borrada). «Block private/bogon» xa estaban desmarcados.
- `publicar-web.sh` corrixido (descartaba as respostas de OPNsense) e
  executado en pve1 e pve3. Comprobado: desde pve3, `https://192.168.0.211:8443` dá 200.

- Router: porto público redirixido a pve1 (`192.168.0.211:8443`). Comprobado
  desde datos móbiles: a web ábrese (con `https://`).

Falta:
- Entrar en Nextcloud cun usuario do LDAP e mirar en Zabbix os catro en verde.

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
- Documentado (LEEMEYARA, guía e Word) o 2026-12-06.

## 2026-12-06 · Word: pve2 como nodo completo e Ceph

- Commit: o deste día.
- Aplicado o 2026-12-06: copiado sobre o orixinal (`revisado/…docx`).
- Cambiado: apartado 4.1 (troncal polo cable e túnel VXLAN, táboa de nodos,
  Ceph en vez da replicación ZFS), plan de continuidade, 5.2, táboa de
  dificultades 5.3 (pve2, VBS e unha fila nova das VLANs) e 5.4.
- Figuras 1, 2 e 3 refeitas co script `documentos/diagramas/debuxar.py`
  (Pillow): pve2 con ct-zabbix, o cable con Ceph e a troncal, o túnel VXLAN e
  Ceph en vez da replicación ZFS.

## 2026-12-06 · Word: plan de empresa e apartados que faltaban

- Commit: o deste día.
- Aplicado o 2026-12-06: copiado sobre o orixinal (`revisado/…docx`).
- Redactados: 1 (motivación), 5.1 (Gantt, figura 5), 6.1-6.4 (SL de dous
  socios, centro de datos, logotipo na figura 6, misión e valores, persoal),
  7.1-7.4 (investimento, custos, previsión a tres anos, punto de equilibrio e
  financiamento), 8.1-8.2 e 9. Bibliografía ampliada; índice automático na
  portada; formato A4, márxenes de 2,5 cm, Arial e idioma galego.
- Revisar: as cifras marcadas como estimación (memoria, xestoría, seguro,
  prezos, clientes, retribucións, xuros e marketing) e as datas previstas do
  Gantt.
- Queda: centro e data de entrega, relación coa FCT e borrar a «Guía de
  traballo» antes de entregar.

## 2026-12-07 · IP flotante para a web desde fóra (keepalived)

Agora o router redirixe o porto público a pve1, pero a entrada da web só
funciona no nodo onde está OPNsense (`vmbr2` é local). Se cae pve1, a HA leva
OPNsense a pve3 ou a pve2 e a web deixa de verse ata cambiar o router. Cunha
IP flotante (`192.168.0.210`) que keepalived pon sempre no nodo de OPNsense,
o router apunta a ela e non hai que tocalo nunca máis.

- Commit: o deste día (`scripts/ip-flotante.sh`; `publicar-web.sh` só cambia
  nos comentarios: xa colle o porto en calquera IP de `vmbr0`).
- Antes de empezar: no router, comprobar que `192.168.0.210` está fóra do
  rango DHCP e que ningún equipo a usa (`ping -c2 192.168.0.210` sen
  resposta). Se non, escoller outra e pasala como `IP_FLOTANTE=.../24`.
- Corte: uns segundos da web desde fóra ao cambiar o router (paso 5).
- Aplicar, en orde:
  1. pve2 aínda non publica a web: `ssh root@192.168.0.212 'bash -s' < scripts/publicar-web.sh`
     (pve2 xa ten `vmbr2` e o NAT desde que é nodo completo).
  2. IP flotante nos tres nodos (instala keepalived):
     ```
     ssh root@192.168.0.211 'bash -s' < scripts/ip-flotante.sh
     ssh root@192.168.0.212 'bash -s' < scripts/ip-flotante.sh
     ssh root@192.168.0.213 'bash -s' < scripts/ip-flotante.sh
     ```
     En pve1 debe dicir que ten a IP; en pve2 e pve3, «de reserva (FAULT)».
  3. Comprobar desde o equipo de Eloy: `ping -c2 192.168.0.210` e
     `curl -k -o /dev/null -w '%{http_code}\n' https://192.168.0.210:8443` (200).
     Se o ping non responde, a ponte da wifi de VirtualBox non deixa pasar a
     IP secundaria: mirar `journalctl -u keepalived` en pve1 e
     `ip neigh | grep 192.168.0.210` no equipo. Se non hai maneira, retirala
     (`--quitar` nos tres) e seguir co router a pve1.
  4. Proba de movemento sen tocar o router aínda:
     `ha-manager crm-command node-maintenance enable pve1`. Cando OPNsense
     estea «started» noutro nodo (`ha-manager status`), a IP debe estar nese
     nodo (`ip -4 a show vmbr0`) e o `curl` do paso 3 volver dar 200. Despois
     `... node-maintenance disable pve1` e comprobar que volve a pve1.
  5. Router: cambiar o destino da redirección do porto público de
     `192.168.0.211` a `192.168.0.210`. Comprobar desde datos móbiles.
  6. Ao rematar: `LEEMEYARA.md` (apartado 2, «Web publicada», e a táboa de
     scripts), a guía e `opnsense/LEEME.md` (apartado 7).
- Ollo: se o cortalumes de Proxmox estivese activado, hai que permitir VRRP
  (protocolo 112) entre os nodos. Mentres pve1 estea caído, pve2 segue sen
  troncal (o túnel VXLAN sae de pve1): é outro cambio.

## 2026-12-10 · Discos de copias de pve2 (1 GB) demasiado pequenos

- Commit: ningún (só operación).
- Problema: o PBS de pve2 ten un RAID-Z1 de tres discos de 1 GB (1,8 GB útiles),
  dos tempos do PC vello; as copias do clúster xa ocupan 4 GB, así que a
  sincronización encheríao. pve1 e pve3 teñen uns 190 GB.
- Corte: ningún nos servizos (ct-zabbix pasa a outro nodo mentres pve2 está apagado).
- Aplicar:
  1. Apagar pve2 (`ssh root@192.168.0.212 poweroff`).
  2. No PC con Windows, en PowerShell, ampliar os tres discos (por exemplo a
     64 GB cada un; mirar antes o espazo libre):
     `cd "$env:USERPROFILE\VirtualBox VMs\pve2"` e, para cada un,
     `& "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe" modifymedium disk pve2-pbs1.vdi --resize 65536`
     (o mesmo con `pve2-pbs2.vdi` e `pve2-pbs3.vdi`; comprobar os nomes con `dir *.vdi`).
  3. Arrancar pve2 e, nel: `zpool set autoexpand=on copias` e
     `for d in $(zpool list -vHP copias | awk '/VBOX_HARDDISK/{print $1}'); do zpool online -e copias $d; done`
     (os discos aparecen co seu id, `ata-VBOX_HARDDISK_…`); comprobar con `zpool list copias`.
  4. Sincronizar: `proxmox-backup-manager sync-job run desde-principal`.

## 2026-12-11 · Sen Docker: servizos sen configurar para Yara, sen ZFS «datos» e VPN

- Commit: o deste día.
- Aplicado no clúster o 2026-12-11: contedores recreados limpos (Terraform,
  `-replace` de contedores, HA e regras), pool ZFS `datos` e `zfs-datos`
  quitados, Ansible novo (só paquetes apt; segunda execución `changed=0`).
  OPNsense reseteado de fábrica por Eloy.
- Falta, Eloy:
  1. `sudo ENDPOINT=<IP pública> ./scripts/vpn-wireguard.sh` no seu equipo.
  2. Router: porto UDP 51820 cara ao equipo de Eloy (192.168.0.69).
  3. Usuario `yara@pve` en Proxmox (guía de Yara, apartado 0) e pasarlle por
     privado `vpn/yara.conf`, o seu contrasinal e o de root dos contedores.
  4. Copiar o Word ao orixinal (`revisado/…docx`).
- Falta, Yara: configurar todo seguindo `documentos/Guía de configuración dos servizos.md`.
- Corte: todos os servizos e a web desde fóra, ata que Yara configure OPNsense
  e cada servizo.
