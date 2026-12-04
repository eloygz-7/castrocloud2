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

