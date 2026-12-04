# Alta dispoñibilidade (HA): se cae un nodo, os seus contedores arrancan sós
# noutro nodo nun ou dous minutos.
#
# Os discos están en Ceph (ceph.tf), que todos os nodos ven á vez: non fai
# falta replicar nada. Se o nodo cae, o servidor arranca no outro nodo de
# servizos co disco tal e como estaba no momento da caída.
#
# Na demo só pve1 e pve3 levan servizos: pve2 (PC con Windows) non ten RAM
# para eles e só achega o quórum, a súa copia de Ceph e o PBS secundario.
# Co PC novo, var.pve2_servizos = true fai dos tres nodos iguais: cada
# servidor ten un nodo preferido e pode ir a calquera dos outros dous.

# 1. Cada contedor pasa a estar xestionado pola HA de Proxmox
resource "proxmox_haresource" "contedores" {
  for_each = local.contedores

  resource_id  = "ct:${proxmox_virtual_environment_container.servizo[each.key].vm_id}"
  state        = "started"
  max_restart  = 1
  max_relocate = 1
  comment      = "${each.key} (Terraform)"
}

# 2. Preferencia de nodo: cada contedor volve ao seu nodo cando este se recupera.
#    strict = true: nunca se moven a un nodo que non estea na lista (pve2,
#    mentres pve2_servizos sexa false). Só hai regra para os nodos que son
#    preferidos de algún servidor (unha regra sen recursos non se admite).
resource "proxmox_harule" "preferencia" {
  for_each = setintersection(local.servizos, toset(concat(
    [for ct in local.contedores : ct.nodo], [var.opnsense.nodo]
  )))

  rule    = "preferir-${each.key}"
  type    = "node-affinity"
  comment = "Os contedores de ${each.key} prefiren ese nodo"
  resources = concat(
    [for nome, ct in local.contedores : proxmox_haresource.contedores[nome].resource_id if ct.nodo == each.key],
    var.opnsense.nodo == each.key ? [proxmox_haresource.opnsense.resource_id] : []
  )
  nodes  = { for n in local.servizos : n => (n == each.key ? 2 : 1) }
  strict = true

  # Un nodo novo (pve2) ten que ter a troncal e a saída antes de que a HA
  # lle mande servidores
  depends_on = [proxmox_network_linux_bridge.troncal, proxmox_network_linux_bridge.saida]
}
