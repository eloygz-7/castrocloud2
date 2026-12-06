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

## 2026-12-04 · pve2 como nodo completo (despois de mover pve2 ao PC novo)

**2026-12-06:** pasos 1 e 2 feitos (pve2 con 8 GB, 4 núcleos e `svm` = 4 tras
quitar VBS en Windows, ver `documentos/Incidencias.md`). **Paso 3 fallou:**
`troncal-polo-cable.sh` cambia o adaptador 2 de pve1 e pve3 en quente e
VirtualBox non o aplica ben (pve3 non recibía nada pola troncal, e nin sequera
volvendo con `--volver`). Arranxouse apagando e acendendo pve3 e pve1 desde
VirtualBox. **Próximo intento:** co script cambiar o adaptador cos nodos
APAGADOS (`modifyvm`), e despois arrancalos.

pve2 deixa de ser só de quórum: 8 GB, 4 núcleos, as VLANs polo cable e
ct-zabbix como servidor seu; a HA pode mover calquera servidor a calquera dos
tres nodos. O código xa está, pero **apagado** (`pve2_servizos = false`): un
`terraform apply` normal non cambia nada ata activalo no paso 6.

- Commit: o deste día (`pve2_servizos` e `reparto_pve2` en Terraform,
  `scripts/preparar-pve2-completo.ps1`, `scripts/troncal-polo-cable.sh`,
  `configurar-ceph.sh` con `LENTOS=` baleiro).
- Antes de empezar: **a entrada anterior feita** (pve2 xa no PC novo e
  estable un día, coa sincronización do PBS ben).
- Corte: uns segundos de rede nos servidores ao pasar a troncal ao cable
  (paso 3) e 1-2 min de Zabbix cando a HA o move a pve2 (paso 7).
- Aplicar, en orde:
  1. PC novo, Windows (como administrador), para a virtualización aniñada:
     `bcdedit /set hypervisorlaunchtype off`; en Seguridade de Windows →
     Seguridade do dispositivo → Illamento do núcleo, «Integridade da
     memoria» desactivada; reiniciar o PC.
  2. pve2 (en pve1 antes: `ceph osd set noout`): apagala e, desde `scripts`,
     `powershell -ExecutionPolicy Bypass -File .\preparar-pve2-completo.ps1 -Adaptador "<a tarxeta do cable>"`.
     Arrancala, `ceph osd unset noout` e comprobar dentro de pve2
     `grep -c svm /proc/cpuinfo` (máis de 0).
  3. Equipo de Eloy: `./scripts/troncal-polo-cable.sh`. Ao rematar fai ping a
     `192.168.56.2`, `10.10.10.12` e `10.10.20.11`: os tres «ben». Se algo
     falla, `./scripts/troncal-polo-cable.sh --volver` e revisar.
  4. **Proba de que as VLANs chegan a pve2** (en pve2; pode que o controlador
     de rede de Windows quite as etiquetas):
     ```
     ip link set enp0s8 up
     ip addr add 192.168.56.12/24 dev enp0s8 && ping -c2 192.168.56.2
     ip link add link enp0s8 name proba10 type vlan id 10
     ip addr add 10.10.10.250/24 dev proba10 && ip link set proba10 up && ping -c2 10.10.10.1
     ip link del proba10; ip addr del 192.168.56.12/24 dev enp0s8
     ```
     Se o primeiro ping vai e o segundo non, Windows quita as etiquetas: nas
     propiedades avanzadas da tarxeta, «Priority & VLAN» desactivado
     (Realtek) ou a clave `MonitorModeEnabled = 1` no rexistro (Intel), e
     repetir. Se non hai maneira, **parar aquí**: pve2 segue de quórum e a
     troncal polo cable non molesta.
  5. Ceph en pve2 (xestor e lecturas no seu OSD):
     `ssh root@192.168.0.212 'LENTOS= XESTORES=pve1,pve2,pve3 bash -s' < scripts/configurar-ceph.sh`.
     Comprobar `ceph osd tree` e `ceph osd dump | grep primary_affinity` (o OSD de pve2 xa non aparece con 0).
  6. En `terraform.tfvars`: `pve2_servizos = true`. Despois `terraform plan`:
     só engade `vmbr1` e `vmbr2` en pve2, a plantilla en pve2 e a regra
     `preferir-pve2`; cambia no sitio as regras de pve1 e pve3 (pve2 como
     reserva, ct-zabbix sae da de pve3) e a rede de ct-zabbix. **Ningún
     destroy nin «must be replaced».**
  7. Aplicar en dúas veces (un servidor non pode estar en dúas regras á vez):
     `terraform apply -target='proxmox_harule.preferencia["pve1"]' -target='proxmox_harule.preferencia["pve3"]'`
     (crea tamén a rede de pve2) e despois `terraform apply`. A HA move
     ct-zabbix a pve2: `ha-manager status` ata velo «started» en pve2.
  8. NAT de pve2 para OPNsense: `ssh root@192.168.0.212 'bash -s' < scripts/configurar-nat.sh`.
  9. Comprobar: `http://10.10.20.11` (Zabbix cos catro en verde), `ceph -s`
     (HEALTH_OK, 3 mgr) e a HA: `ha-manager crm-command node-maintenance enable pve2`
     (ct-zabbix vai a pve1 ou pve3) e `... disable pve2` (volve).
  10. Ao rematar: `LEEMEYARA.md` (apartado 2: pve2 con servizos e o debuxo),
      a guía (apartados 0, 1, 7 e 8) e o Word.
