# CastroCloud · Rede dos nodos de servizos: troncal con VLANs e saída de OPNsense.
#
#   vmbr0  wifi da casa (192.168.0.0/24): acceso aos nodos (xa existía)
#   vmbr1  troncal con VLANs entre os nodos de servizos e o equipo de administración,
#          polo cable entre os dous equipos (scripts/troncal-polo-cable.sh). Sen
#          etiqueta vai a rede de administración 192.168.56.0/24; con etiqueta, as
#          VLANs de var.vlans. OPNsense enruta entre elas e aplica o cortalumes.
#          A pve2 chega por un túnel VXLAN desde pve1 (var.tunel_troncal), porque
#          Windows quita as etiquetas do cable: en pve2 o túnel é o único porto de
#          vmbr1 e en pve1 un porto máis (sen bucles: pve3 só polo cable).
#   vmbr2  rede interna do nodo pola que OPNsense sae a Internet: o nodo fai
#          NAT (scripts/configurar-nat.sh), porque a wifi non deixa pasar MAC
#          aniñadas. Na produción, a WAN de OPNsense iría directa ao router.

locals {
  portos_troncal = {
    for n in local.servizos : n => (
      n == "pve2" ? [var.tunel_troncal.interface] :
      n == var.tunel_troncal.nodo && var.pve2_servizos ? [var.interface_troncal, var.tunel_troncal.interface] :
      [var.interface_troncal]
    )
  }
}

resource "proxmox_network_linux_bridge" "troncal" {
  for_each = local.servizos

  node_name  = each.key
  name       = "vmbr1"
  ports      = local.portos_troncal[each.key]
  vlan_aware = true
  comment    = "CastroCloud: troncal con VLANs (Terraform)"
}

resource "proxmox_network_linux_bridge" "saida" {
  for_each = local.servizos

  node_name = each.key
  name      = "vmbr2"
  address   = var.saida_opnsense
  comment   = "CastroCloud: saída a Internet de OPNsense con NAT do nodo (Terraform)"
}
