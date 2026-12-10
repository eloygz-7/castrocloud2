# CastroCloud · Guion do vídeo

Duración prevista: **12 minutos** (o centro pide de 5 a 15). Dúas voces: **A**
(parte técnica) e **B** (servizo e empresa). Os tempos son orientativos.

## Antes de gravar

- Clúster acendido e san: `ceph -s` en HEALTH_OK, `pvecm status` con 3 votos,
  `ha-manager status` sen erros. Se estaba apagado, `ceph osd unset noout`.
- Ter abertos de antemán, cada un na súa lapela: a web de Proxmox (pve1),
  Nextcloud, a web de CastroCloud, Zabbix e OPNsense; e unha terminal con SSH
  a pve1. Zoom do navegador e da terminal ao 125-150 %.
- Crear antes un cliente de proba para a demo (por exemplo `despacho-demo`,
  plan básico, cun usuario sen correo) e iniciar sesión unha vez con el en
  Nextcloud, para que a gravación non dependa diso.
- **Non poden saír na pantalla:** contrasinais (nin o CSV de `altas/`, nin os
  ficheiros de `ansible/segredos/` ou `terraform.tfvars`), a IP pública da
  casa, a configuración do router nin correos de persoas. Revisar a gravación
  antes de subila.
- Gravar con OBS: pantalla completa e micrófono; mellor por escenas, unha por
  apartado, e unilas despois.

## Escenas

### 1. Presentación (0:00-0:45) · B

**Pantalla:** portada (título e logotipo de CastroCloud).

> Ola. Somos [nomes] e este é o noso proxecto de ASIR: CastroCloud, unha nube
> privada para pemes e despachos profesionais de Galicia, cos datos en España,
> en alta dispoñibilidade e feita con software libre.

### 2. O problema e o servizo (0:45-2:00) · B

**Pantalla:** apartado 2 do documento (táboa de plans) ou unha diapositiva.

> Moitos despachos gardan datos persoais en Google Drive ou Microsoft 365, en
> servidores fóra da UE e sen control real sobre eles, o que choca co RGPD.
> CastroCloud ofrece o mesmo: ficheiros compartidos na nube, e tamén
> servidores virtuais, cos datos nun centro de datos en España e
> soporte próximo, en galego e castelán.

- Os tres plans: Básico, Profesional e Empresa, por persoa usuaria e mes.
- O IaaS: servidores S, M e L.

### 3. Arquitectura (2:00-3:45) · A

**Pantalla:** figuras 1, 2 e 3 do documento (rede física, rede lóxica e
servizos).

> A mostra funcional ten tres nodos de Proxmox VE en dous ordenadores. Os
> discos dos servidores están en Ceph, replicados nos tres nodos, así que se
> un nodo cae, os outros dous teñen os datos e a alta dispoñibilidade arranca
> alí os servizos.

- A rede: VLAN 10 (servizos), 20 (xestión) e 30 (IaaS), separadas pola devasa
  OPNsense.
- O cable entre os dous ordenadores leva Ceph e, por un túnel VXLAN, as VLANs.
- Os catro servidores: Nextcloud, web, servizos (DNS e LDAP) e Zabbix, en
  contedores con Docker.

### 4. Infraestrutura como código (3:45-5:00) · A

**Pantalla:** o repositorio en VS Code: `terraform/`, `ansible/` e `scripts/`.

> Nada se fixo a man: Terraform crea os contedores, as redes e a alta
> dispoñibilidade en Proxmox; Ansible instala e configura os servizos; e os
> scripts de Bash fan as tarefas do día a día.

- Ensinar `terraform/` (un recurso de contedor) e `ansible/sitio.yml` (os
  roles).
- Na terminal: `terraform plan` → «No changes». A infraestrutura real coincide
  co código.

### 5. Proxmox e Ceph (5:00-6:00) · A

**Pantalla:** web de Proxmox.

- Vista do centro de datos: os tres nodos en verde e os contedores en cada un.
- Ceph: estado HEALTH_OK, 3 monitores e 3 OSD.
- Alta dispoñibilidade: os recursos e as regras por nodo.

### 6. O servizo para o cliente (6:00-8:00) · B

**Pantalla:** terminal e despois Nextcloud.

1. Alta dun cliente nun só comando (mostrar só a saída, **non o CSV**):
   `./scripts/alta-cliente.sh despacho-demo2 basico persoa1`
   > En segundos crea o grupo e a persoa no directorio LDAP e, en Nextcloud,
   > a cota do plan e a carpeta común do despacho.
2. Nextcloud co usuario de proba: subir un ficheiro á carpeta do despacho e
   compartilo cunha ligazón.
3. A web de CastroCloud (WordPress) e a entrada do Gantt no blog.
4. IaaS (opcional, se dá tempo): mostrar en Proxmox un servidor da VLAN 30
   creado con `crear-servidor-iaas.sh`.

### 7. Proba de alta dispoñibilidade (8:00-9:30) · A

**Pantalla:** web de Proxmox (con Zabbix nunha segunda xanela, se se pode).

> Imos simular a avaría dun nodo.

- Poñer pve2 en mantemento (`ha-manager crm-command node-maintenance enable pve2`)
  ou apagalo.
- Mostrar como ct-zabbix sae de pve2 e arranca noutro nodo (nas probas tardou
  uns 46 segundos), mentres Ceph segue funcionando.
- Volver activar pve2 (`... node-maintenance disable pve2`) e ver como o
  contedor volve.

### 8. Seguridade e copias (9:30-10:30) · A

**Pantalla:** OPNsense, Proxmox Backup Server e Zabbix.

- OPNsense: as interfaces das VLANs e as regras (o IaaS non chega aos
  servizos internos).
- Copia diaria ao PBS de pve1, que os outros PBS sincronizan cada noite
  (pve2 só cando se amplíen os seus discos: CAMBIOS-PENDENTES); se o clúster
  estaba apagado ás 02:00, a copia faise ao arrancar. `probar-restauracion.sh`
  restaura unha copia e comproba que arranca.
- Zabbix: os catro servidores en verde e un gráfico.

### 9. Plan de empresa (10:30-11:30) · B

**Pantalla:** apartados 6 e 7 do documento (táboas).

> CastroCloud sería unha sociedade limitada de dous socios, cos servidores
> nun centro de datos en Madrid.

- Investimento inicial: uns 25.000 € en servidores, discos e switches.
- Prezos por persoa usuaria e mes, ao nivel de Google e Microsoft.
- Previsión: perdas os dous primeiros anos e resultado positivo no terceiro,
  cun punto de equilibrio arredor de 90 clientes.

### 10. Dificultades e conclusións (11:30-12:15) · A e B

**Pantalla:** táboa de dificultades (apartado 5.3) e logotipo para pechar.

- A: Os maiores problemas foron a rede: a wifi non deixa pasar as VLANs, e a
  tarxeta de rede de Windows quitaba as etiquetas, o que se resolveu cun túnel
  VXLAN.
- B: O proxecto demostra que unha pequena empresa pode ofrecer unha nube
  segura e soberana con software libre.
- Ambos: Grazas pola atención.

## Despois de gravar

- Revisar o vídeo enteiro buscando contrasinais, IPs públicas ou correos.
- Subilo como «non listado» (se é a YouTube) e enlazalo no blog e no
  documento.
- Apagar o clúster como sempre: `ceph osd set noout` e os tres nodos á vez.
