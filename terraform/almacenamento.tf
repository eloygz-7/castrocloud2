# Almacenamento local: un pool ZFS chamado «datos» en cada nodo, sobre un disco
# propio. Antes gardaba os servidores e replicábaos entre nodos; desde Ceph
# (ceph.tf) os servidores están en «ceph-datos» e este pool queda libre (para
# probas ou restauracións rápidas). Non se borra desde aquí: quitalo de
# Terraform destruiría o pool.

locals {
  # Nodos do clúster (Ceph e ZFS van nos tres) e nodos que executan os servizos
  # (local.servizos: pve1 e pve3; tamén pve2 con var.pve2_servizos = true).
  nodos    = toset(["pve1", "pve2", "pve3"])
  servizos = toset(concat(var.nodos_servizos, var.pve2_servizos ? ["pve2"] : []))

  # Os servidores co seu nodo preferido: con pve2_servizos, os de
  # var.reparto_pve2 cambian de nodo (a HA móveos, sen recrealos)
  contedores = {
    for nome, ct in var.contedores : nome => merge(ct, {
      nodo = var.pve2_servizos ? lookup(var.reparto_pve2, nome, ct.nodo) : ct.nodo
    })
  }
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
