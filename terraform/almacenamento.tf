# Nodos do clúster e reparto dos servidores. Todo o almacenamento dos
# servidores está en Ceph (ceph.tf); o pool ZFS «datos» que había en cada nodo
# quitouse o 2026-12-11. Os PBS seguen cos seus discos ZFS propios para as
# copias (configurar-pbs.sh), fóra de Ceph a propósito.

locals {
  # Nodos do clúster (Ceph vai nos tres) e nodos que executan os servizos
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
