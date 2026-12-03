# Alta dispoñibilidade (HA): se cae un nodo, os seus contedores arrancan sós
# noutro nodo nun ou dous minutos.
#
# Os discos están en Ceph (ceph.tf), que todos os nodos ven á vez: non fai
# falta replicar nada. Se o nodo cae, o servidor arranca no outro nodo de
# servizos co disco tal e como estaba no momento da caída.
#
# Na demo só pve1 e pve3 levan servizos: pve2 (PC con Windows) non ten RAM
# para eles e só achega o quórum, a súa copia de Ceph e o PBS secundario. Nun
# CPD real os tres nodos serían iguais e bastaría con engadir pve2 a
# var.nodos_servizos.

# 1. Cada contedor pasa a estar xestionado pola HA de Proxmox
resource "proxmox_haresource" "contedores" {
  for_each = var.contedores

  resource_id  = "ct:${proxmox_virtual_environment_container.servizo[each.key].vm_id}"
  state        = "started"
  max_restart  = 1
  max_relocate = 1
  comment      = "${each.key} (Terraform)"
}

# 2. Preferencia de nodo: cada contedor volve ao seu nodo cando este se recupera.
#    strict = true: nunca se moven a un nodo que non estea na lista (pve2).
resource "proxmox_harule" "preferencia" {
  for_each = local.servizos

  rule    = "preferir-${each.key}"
  type    = "node-affinity"
  comment = "Os contedores de ${each.key} prefiren ese nodo"
  resources = concat(
    [for nome, ct in var.contedores : proxmox_haresource.contedores[nome].resource_id if ct.nodo == each.key],
    var.opnsense.nodo == each.key ? [proxmox_haresource.opnsense.resource_id] : []
  )
  nodes  = { for n in local.servizos : n => (n == each.key ? 2 : 1) }
  strict = true
}
