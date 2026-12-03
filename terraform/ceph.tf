# CastroCloud · Ceph: almacenamento compartido entre os tres nodos.
#
# Cada nodo achega un disco propio (OSD) e Ceph garda cada bloque en tres
# copias, unha por nodo (size 3, min_size 2). Os discos dos servidores xa non
# están nun só nodo: calquera nodo os ve ao momento, así que a alta
# dispoñibilidade arranca o servidor noutro nodo sen perder nada (antes, coa
# replicación de ZFS, perdíanse ata 5 minutos) e sen tarefas de replicación.
#
#   vmbr3  rede de Ceph 10.30.0.0/24 na terceira tarxeta da MV (enp0s9): por ela
#          van as copias entre OSD e o acceso dos nodos aos discos. Separada da
#          wifi (corosync e web) e da troncal (servidores), para que o tráfico
#          de Ceph non os afogue.
#
# Terraform só crea a rede. A instalación de Ceph (monitores, xestores, OSD e o
# pool «ceph-datos») faise unha vez en cada nodo con scripts/configurar-ceph.sh,
# porque o provedor de Proxmox non xestiona Ceph.

resource "proxmox_network_linux_bridge" "ceph" {
  for_each = local.nodos

  node_name = each.key
  name      = "vmbr3"
  address   = "${var.ceph.rede}.${var.ceph.ips[each.key]}/24"
  ports     = [var.ceph.interface]
  comment   = "CastroCloud: rede de Ceph (Terraform)"
}
