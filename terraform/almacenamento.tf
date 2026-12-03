# Almacenamento local: un pool ZFS chamado «datos» en cada nodo, sobre un disco
# propio. Antes gardaba os servidores e replicábaos entre nodos; desde Ceph
# (ceph.tf) os servidores están en «ceph-datos» e este pool queda libre (para
# probas ou restauracións rápidas). Non se borra desde aquí: quitalo de
# Terraform destruiría o pool.

locals {
  # Nodos do clúster (Ceph e ZFS van nos tres) e nodos que executan os servizos
  # (local.servizos: pve1 e pve3).
  nodos    = toset(["pve1", "pve2", "pve3"])
  servizos = toset(var.nodos_servizos)
}

# 1. O pool ZFS en cada nodo (o disco ten que estar baleiro)
resource "proxmox_node_disk_zfs" "datos" {
  for_each = local.nodos

  node_name   = each.key
  name        = "datos"
  devices     = [var.disco_zfs]
  raidlevel   = "single"
  compression = "lz4"
  ashift      = 12
  add_storage = false
}

# 2. Un único almacenamento do clúster que apunta ao pool de cada nodo
resource "proxmox_storage_zfspool" "datos" {
  id             = "zfs-datos"
  zfs_pool       = "datos"
  content        = ["rootdir", "images"]
  nodes          = local.nodos
  thin_provision = true

  depends_on = [proxmox_node_disk_zfs.datos]
}
