# CastroCloud · Rexistro de incidencias

Incidencias atopadas ao montar e operar a infraestrutura, coa causa, a
solución aplicada e o que se cambiou para que non se repita. Serven para a
memoria do proxecto e para a exposición.

| Data | Incidencia | Causa | Solución | Prevención |
|---|---|---|---|---|
| 2026-12-03 | A instalación de Ceph en pve2 descargaba os paquetes a 16 KB/s (máis dunha hora prevista). | pve2 sae a Internet pola wifi do PC con Windows, moi lenta. | Copiáronse os paquetes `.deb` xa descargados en pve1 a pve2 pola rede de Ceph e relanzouse a instalación (uns minutos). | Nada no código: anótase como recurso. |
| 2026-12-03 | Mover os discos dos servidores a Ceph ía a 1 MB/s (unhas 3 horas previstas). | Os OSD de pve1 e pve3 estaban no mesmo disco USB externo que o resto de discos das MV: latencia de 300-380 ms. | Apagáronse pve1 e pve3 (`ceph osd set noout`) e moveuse o disco de Ceph de cada un ao NVMe interno (`VBoxManage modifymedium --move`). Latencia: 1 ms. | `preparar-ceph-virtualbox.sh` crea agora o disco de Ceph no disco interno. |
| 2026-12-03 | Despois de volver conectar o cable, Ceph seguía indo a 1 MB/s. | A tarxeta `eno1` negociou 10 Mb/s en vez de 1000 Mb/s. | Volveuse conectar ben o cable: 1000 Mb/s. | Comprobar `cat /sys/class/net/eno1/speed` (debe dar `1000`). |
| 2026-12-03 | A web de WordPress caeu tras mover o disco de ct-web a Ceph: Docker non arrancaba. | En ZFS os datos ían comprimidos (2,4 GB); en Ceph (ext4) ocupan 4,1 GB e o disco de 4 GB encheuse ao 100 %. | `pct resize` de ct-web a 8 GB (e, por marxe, ct-zabbix a 6 GB e ct-servizos a 3 GB) e arranque de Docker. | `disco` actualizado en `terraform/variables.tf`; mirar `df` antes de mover discos desde ZFS. |
| 2026-12-03 | O OSD de pve2 (24 GB) quedou ao 69 % despois de mover os servidores. | Ceph garda unha copia enteira en cada nodo: o disco máis pequeno limita a capacidade. | Disco ampliado a 40 GB (`modifymedium --resize`, `pvresize`, `lvextend`, `ceph-bluestore-tool bluefs-bdev-expand`): 40 %. | `preparar-ceph-virtualbox.ps1` crea o disco de 40 GB por defecto. |
| 2026-12-03 | A migración manual de ct-web a pve1 para probar a alta dispoñibilidade era rexeitada. | As regras de afinidade son estritas e dan prioridade ao nodo preferido. | Proba feita co modo mantemento de pve3: os tres contedores pasaron a pve1 en 45 s e volveron en 55 s. | Procedemento de proba anotado. |
| 2026-12-03 | En OPNsense, a LAN volvía sempre a `192.168.56.101` aínda que se gardaba `192.168.56.2`. | Na instalación, a WAN de fábrica era `vtnet1` por DHCP. Ao reasignala como LAN fixa, o proceso `dhclient` de `vtnet1` seguía vivo e o servidor DHCP de VirtualBox (`vboxnet0`) devolvíalle `.101`, pisando a IP fixa. | Comprobouse na consola (`config.xml` con `.2`, `ifconfig` con `.101`, `dhclient` activo) e reiniciouse OPNsense: queda en `192.168.56.2`. | `opnsense/LEEME.md`: reiniciar despois de cambiar as IP na consola. |
| 2026-12-03 | Na consola de OPNsense, a asignación das VLANs fallaba («Invalid interface name 'vlan010'»). | O nome que lle dá OPNsense á VLAN non é `vlan010`. | As VLANs créanse desde a web, onde se ven os nomes. | `opnsense/LEEME.md` actualizado. |
