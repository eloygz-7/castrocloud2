# CastroCloud · Guía de configuración dos servizos

Guía para que Yara configure, desde a súa casa, todos os servizos de
CastroCloud. A infraestrutura xa está montada e os programas instalados, pero
**sen configurar**:

```
Proxmox (3 nodos, Ceph, HA, copias)  →  Terraform (crea os contedores)
                                     →  Ansible (instala os paquetes con apt)
                                     →  servizos: os configura Yara con esta guía
```

| Servidor | IP | Que trae instalado (sen configurar) |
|---|---|---|
| OPNsense (MV 200, pve1) | 192.168.56.2 (LAN) | OPNsense 26.7 coa configuración de fábrica |
| ct-servizos (213) | 10.10.10.13 | OpenLDAP (`slapd`), LDAP Account Manager (con Apache), Bind9 |
| ct-nextcloud (211) | 10.10.10.11 | Nginx, PHP 8.4, MariaDB |
| ct-web (212) | 10.10.10.12 | Nginx, PHP 8.4, MariaDB |
| ct-zabbix (214) | 10.10.20.11 | Zabbix 7.0 (servidor e web), Nginx, PHP 8.4, MariaDB |
| Os catro | — | Axente de Zabbix (`zabbix-agent2`) coa configuración de fábrica |

Séguese **en orde**: sen OPNsense non hai rede nas VLANs; sen o DNS e o LDAP,
Nextcloud non ten usuarios; e Zabbix vai ao final para vixiar todo.

Convencións:
- `<...>` é un valor que escolle Yara (contrasinais) ou que lle pasa Eloy.
  **Os contrasinais non se escriben neste documento nin no repositorio**:
  gárdanse nun xestor de contrasinais.
- Os comandos `#` execútanse como root na consola do contedor (apartado 2).

---

## 0. Antes de empezar (fai Eloy, unha vez)

1. **VPN no seu equipo** (desde a carpeta do proxecto):
   ```bash
   sudo ENDPOINT=<IP pública ou dominio da casa> PORTO_PUBLICO=<porto do router> ./scripts/vpn-wireguard.sh
   ```
2. **Router:** reenviar o porto UDP público (o de `PORTO_PUBLICO`) ao porto
   **51820** do equipo de Eloy (192.168.0.69).
3. **Usuario de Yara en Proxmox** (en pve1, `ssh root@192.168.0.211`):
   ```bash
   pveum user add yara@pve --comment "Yara"
   pveum passwd yara@pve                       # Eloy escribe un contrasinal inicial
   pveum acl modify / --users yara@pve --roles Administrator
   ```
4. Pasarlle a Yara, **por privado** (nunca por correo nin no repositorio):
   - o ficheiro `vpn/yara.conf`;
   - o contrasinal inicial de Proxmox;
   - o contrasinal de root dos contedores: `terraform -chdir=terraform output -raw contrasinal_root`.

## 1. Conectarse pola VPN

1. Instalar **WireGuard** (wireguard.com/install) e **importar** `yara.conf`
   («Import tunnel from file»). Activar o túnel.
2. Comprobar: abrir `https://192.168.0.211:8006`. O navegador avisa do
   certificado (é propio): aceptar.

Pola VPN chégase a: os nodos de Proxmox (192.168.0.211, .212 e .213), a rede do
cable (192.168.56.0/24, onde está a LAN de OPNsense) e, cando OPNsense estea
configurado, ás VLANs (10.10.0.0/16).

## 2. Proxmox

1. Entrar en `https://192.168.0.211:8006` con `yara`, reino **Proxmox VE
   authentication server**. Cambiar o contrasinal: arriba á dereita → Password.
2. Vista do centro de datos: pve1 (ct-nextcloud e OPNsense), pve2 (ct-zabbix)
   e pve3 (ct-web e ct-servizos). Non mover nin borrar nada: crea Terraform.
3. **Consola dun contedor:** clic no contedor → **Console** → usuario `root` e
   o contrasinal de root dos contedores. Os contedores teñen `nano` para
   editar ficheiros.
4. **Consola de OPNsense:** clic en `200 (opnsense)` → **Console**.

---

## 3. OPNsense: interfaces, VLANs e cortalumes

| Interface | Tarxeta | IP de OPNsense | Rede |
|---|---|---|---|
| WAN | vtnet0 | 10.99.0.2/30, pasarela 10.99.0.1 (o nodo) | Saída a Internet |
| LAN | vtnet1 | 192.168.56.2/24 | Administración (equipo de Eloy: .1) |
| SERVIZOS | VLAN 10 en vtnet1 | 10.10.10.1/24 | ct-nextcloud .11, ct-web .12, ct-servizos .13 |
| XESTION | VLAN 20 en vtnet1 | 10.10.20.1/24 | ct-zabbix .11 |
| IAAS | VLAN 30 en vtnet1 | 10.10.30.1/24 | Servidores dos clientes (.100-.199) |

### 3.1 Consola (asignar interfaces e IP)

Na consola da MV 200, entrar como `root`, contrasinal de fábrica `opnsense`.

1. Opción **1) Assign interfaces**:
   - LAGG: `n`. VLANs: `n` (créanse despois na web).
   - WAN: `vtnet0`. LAN: `vtnet1`. Opcionais: ningunha (Intro).
   - Confirmar con `y`.
2. Opción **2) Set interface IP address**:
   - **LAN**: DHCP `n`; IP `192.168.56.2`; máscara `24`; sen pasarela (Intro);
     IPv6 `n` e baleiro; servidor DHCP na LAN `n`; web por HTTP `n`.
   - **WAN**: DHCP `n`; IP `10.99.0.2`; máscara `30`; pasarela `10.99.0.1`
     (e que sexa a predeterminada); IPv6 `n` e baleiro.
3. Opción **6) Reboot system**, para que non quede ningunha IP de fábrica viva.

### 3.2 Web (`https://192.168.56.2`)

1. Entrar como `root` / `opnsense`. Sae o **asistente**:
   - Nome `opnsense`, dominio `castrocloud.lan`, DNS `1.1.1.1` e `9.9.9.9`.
   - WAN: deixala estática como está e **desmarcar «Block private networks» e
     «Block bogon networks»** (a WAN é unha rede privada, 10.99.0.0/30).
   - LAN: 192.168.56.2/24 (xa está).
   - **Novo contrasinal de root** `<contrasinal OPNsense>`.
2. **VLANs:** Interfaces → Devices → VLAN → **+** tres veces:
   pai `vtnet1`, etiquetas `10`, `20` e `30` (descricións servizos, xestion e iaas).
3. **Asignalas:** Interfaces → Assignments: engadir as tres VLANs (quedan OPT1,
   OPT2 e OPT3). En cada unha: **Enable**, descrición `SERVIZOS`, `XESTION` e
   `IAAS`, IPv4 **Static** con `10.10.10.1/24`, `10.10.20.1/24` e
   `10.10.30.1/24`. Gardar e **Apply changes**.
4. **Alias:** Firewall → Aliases → **+**: nome `REDES_INTERNAS`, tipo Network,
   contido `10.10.0.0/16` e `192.168.56.0/24`.
5. **Regras:** Firewall → Rules, en cada interface (a primeira que coincide gaña):

   | Interface | Acción | Orixe | Destino | Para que |
   |---|---|---|---|---|
   | LAN | (xa vén) permitir | LAN net | calquera | Administración: chega a todo |
   | SERVIZOS | bloquear | SERVIZOS net | IAAS net | Os servizos non entran nos servidores dos clientes |
   | SERVIZOS | permitir | SERVIZOS net | calquera | Internet e o resto de servizos |
   | XESTION | permitir | XESTION net | calquera | Zabbix chega aos axentes de todos |
   | IAAS | permitir | IAAS net | 10.10.10.13, porto 53 (TCP/UDP) | DNS de CastroCloud |
   | IAAS | bloquear | IAAS net | REDES_INTERNAS | Os clientes do IaaS quedan illados |
   | IAAS | permitir | IAAS net | calquera | Só Internet |

6. **NAT de saída:** Firewall → NAT → Outbound: deixalo en **automático**.

**Comprobar:** na consola de ct-nextcloud, `ping -c2 10.10.10.1` e
`ping -c2 1.1.1.1`; e, desde o navegador pola VPN, `http://10.10.10.11` (sae a
páxina de benvida de Nginx). Desde aquí xa se chega a todas as IP 10.10.x.x.

> Copia da configuración: System → Configuration → Backups → **Download**.
> Gardala fóra do repositorio (leva os contrasinais cifrados).

---

## 4. DNS interno (Bind9, ct-servizos)

1. Zona `castrocloud.lan`:
   ```
   # nano /etc/bind/named.conf.local
   ```
   ```
   zone "castrocloud.lan" {
       type master;
       file "/etc/bind/db.castrocloud.lan";
   };
   ```
2. Ficheiro da zona:
   ```
   # nano /etc/bind/db.castrocloud.lan
   ```
   ```
   $TTL 3600
   @   IN  SOA ns.castrocloud.lan. admin.castrocloud.lan. (
           2026121101 ; serie (subila en cada cambio)
           3600 900 604800 3600 )
       IN  NS  ns.castrocloud.lan.
   ns          IN  A      10.10.10.13
   ldap        IN  A      10.10.10.13
   lam         IN  A      10.10.10.13
   nextcloud   IN  A      10.10.10.11
   web         IN  A      10.10.10.12
   blog        IN  CNAME  web
   zabbix      IN  A      10.10.20.11
   opnsense    IN  A      192.168.56.2
   ```
3. Opcións (quen pode preguntar e a quen se reenvían os nomes de fóra):
   ```
   # nano /etc/bind/named.conf.options
   ```
   ```
   options {
       directory "/var/cache/bind";
       listen-on { any; };
       allow-query { 10.10.0.0/16; 192.168.56.0/24; 127.0.0.1; };
       recursion yes;
       forwarders { 1.1.1.1; 9.9.9.9; };
       forward only;
       dnssec-validation no;   // a saída a Internet pasa por dous NAT
   };
   ```
4. Comprobar e aplicar:
   ```
   # named-checkconf && named-checkzone castrocloud.lan /etc/bind/db.castrocloud.lan
   # systemctl restart named
   # dig +short nextcloud.castrocloud.lan @127.0.0.1
   # dig +short debian.org @127.0.0.1
   ```

## 5. Directorio de usuarios (OpenLDAP, ct-servizos)

1. Configurar `slapd` (instalouse sen base de datos):
   ```
   # dpkg-reconfigure slapd
   ```
   - Omitir a configuración: **Non**.
   - Dominio DNS: `castrocloud.lan` (o DN base queda `dc=castrocloud,dc=lan`).
   - Organización: `CastroCloud`.
   - Contrasinal do administrador: `<contrasinal LDAP>`.
   - Borrar a base de datos ao purgar: Non. Mover a base de datos antiga: Si.
2. Comprobar:
   ```
   # systemctl status slapd --no-pager
   # ldapsearch -x -H ldap://localhost -b dc=castrocloud,dc=lan
   ```
   Debe saír a entrada `dc=castrocloud,dc=lan`.

## 6. LDAP Account Manager (LAM, ct-servizos)

Web: `http://10.10.10.13/lam`.

1. **LAM configuration → Edit general settings**: contrasinal mestre de
   fábrica `lam` → cambialo por `<contrasinal mestre LAM>`.
2. **LAM configuration → Edit server profiles** (perfil `lam`, contrasinal `lam`):
   - *General settings*: Server address `ldap://localhost:389`; Tree suffix
     `dc=castrocloud,dc=lan`; List of valid users
     `cn=admin,dc=castrocloud,dc=lan`; idioma Galego ou Español; novo
     contrasinal do perfil.
   - *Account types*: Users, LDAP suffix `ou=usuarios,dc=castrocloud,dc=lan`;
     Groups, `ou=grupos,dc=castrocloud,dc=lan`. Quitar os tipos que non se usan
     (Hosts, Samba domains).
   - Gardar.
3. Entrar en LAM co contrasinal de `cn=admin` (o de `slapd`). LAM avisa de que
   faltan `ou=usuarios` e `ou=grupos` → **Create**.
4. Crear un **grupo** de proba: Groups → New group → `cliente-despacho-demo`.
5. Crear un **usuario**: Users → New user → nome, apelidos, usuario `persoa1`,
   correo; en *Unix*, grupo principal `cliente-despacho-demo`; en *Password*,
   un contrasinal. Gardar.
6. No grupo, engadir `persoa1` como membro.

## 7. Nextcloud (ct-nextcloud)

1. **Base de datos** (MariaDB entra como root sen contrasinal desde a consola):
   ```
   # mariadb
   CREATE DATABASE nextcloud CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci;
   CREATE USER 'nextcloud'@'localhost' IDENTIFIED BY '<contrasinal BD Nextcloud>';
   GRANT ALL PRIVILEGES ON nextcloud.* TO 'nextcloud'@'localhost';
   EXIT;
   ```
2. **Descargar Nextcloud:**
   ```
   # cd /var/www
   # curl -LO https://download.nextcloud.com/server/releases/latest.zip
   # unzip -q latest.zip && rm latest.zip
   # chown -R www-data:www-data /var/www/nextcloud
   ```
3. **PHP:** en `/etc/php/8.4/fpm/php.ini`, `memory_limit = 512M`,
   `upload_max_filesize = 512M` e `post_max_size = 512M`; e en
   `/etc/php/8.4/fpm/pool.d/www.conf`, descomentar `env[PATH] = ...`.
   `systemctl restart php8.4-fpm`.
4. **Nginx:** crear `/etc/nginx/sites-available/nextcloud` co contido do
   **Anexo A**, e activalo:
   ```
   # rm /etc/nginx/sites-enabled/default
   # ln -s /etc/nginx/sites-available/nextcloud /etc/nginx/sites-enabled/
   # nginx -t && systemctl reload nginx
   ```
5. **Asistente** en `http://10.10.10.11`: usuario e contrasinal do
   administrador de Nextcloud; cartafol de datos `/var/www/nextcloud/data`;
   base de datos **MySQL/MariaDB**, usuario `nextcloud`, nome `nextcloud`,
   servidor `localhost`. Non instalar as apps recomendadas.
6. **Tarefas en segundo plano e caché:**
   ```
   # crontab -u www-data -e
   */5 * * * * php -f /var/www/nextcloud/cron.php
   # cd /var/www/nextcloud
   # runuser -u www-data -- php occ background:cron
   # runuser -u www-data -- php occ config:system:set memcache.local --value='\OC\Memcache\APCu'
   # runuser -u www-data -- php occ config:system:set trusted_domains 1 --value=nextcloud.castrocloud.lan
   ```
7. **LDAP:** `runuser -u www-data -- php occ app:enable user_ldap`. Na web:
   Configuración de administración → **Integración LDAP/AD**:
   - Servidor `ldap://10.10.10.13`, porto `389`; DN `cn=admin,dc=castrocloud,dc=lan`
     e o seu contrasinal; DN base `dc=castrocloud,dc=lan`. «Test Base DN».
   - Usuarios: clase `inetOrgPerson`. Atributo de inicio de sesión: `uid`.
   - Grupos: clase `posixGroup`.
   - Avanzado → Directory Settings → **Group-Member association**: `memberUid`
     (os grupos `posixGroup` gardan os membros así).
   - A luz ten que quedar en verde.
8. **Comprobar:** pechar sesión e entrar como `persoa1`.

## 8. WordPress (ct-web)

1. **Base de datos:**
   ```
   # mariadb
   CREATE DATABASE wordpress CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
   CREATE USER 'wordpress'@'localhost' IDENTIFIED BY '<contrasinal BD WordPress>';
   GRANT ALL PRIVILEGES ON wordpress.* TO 'wordpress'@'localhost';
   EXIT;
   ```
2. **Descargar WordPress en galego:**
   ```
   # cd /var/www
   # curl -LO https://gl.wordpress.org/latest-gl_ES.zip
   # unzip -q latest-gl_ES.zip && rm latest-gl_ES.zip
   # chown -R www-data:www-data /var/www/wordpress
   ```
3. **Certificado HTTPS propio** (a web publícase pola IP, sen dominio):
   ```
   # openssl req -x509 -newkey rsa:2048 -nodes -days 825 -subj /CN=web.castrocloud.lan \
       -keyout /etc/ssl/private/web.key -out /etc/ssl/certs/web.crt
   ```
4. **Nginx:** `/etc/nginx/sites-available/wordpress` co **Anexo B**; quitar
   `default`, activalo, `nginx -t && systemctl reload nginx` (como en Nextcloud).
5. **Asistente** en `http://10.10.10.12`: base de datos `wordpress`, usuario
   `wordpress`, servidor `localhost`; título «CastroCloud», usuario
   administrador e contrasinal.
6. **Seguridade:** en `wp-config.php`, antes de «That's all»:
   `define('DISALLOW_FILE_EDIT', true);`.
7. **Entrada do Gantt:** Entradas → Engadir. Menú ⋮ → **Editor de código** e
   pegar `documentos/blog/entrada-gantt.html`; despois, no bloque da imaxe,
   **Substituír** por `documentos/blog/gantt.png`. Título «Planificación do
   proxecto: diagrama de Gantt». Publicar.

### 8.1 Publicar a web en Internet

O router xa leva o porto público a pve1:8443, e pve1 pásao á WAN de OPNsense
(`scripts/publicar-web.sh`). Falta o último salto, en OPNsense:
Firewall → NAT → **Destination NAT** → **+**: interface WAN, protocolo TCP,
destino «WAN address», porto `8443`; redirixir a `10.10.10.12`, porto
`443 (HTTPS)`; **Firewall rule: Permitir**. Gardar e aplicar. Comprobar desde
o móbil con datos: `https://<IP pública>:<porto público>`.

## 9. Zabbix (ct-zabbix)

1. **Base de datos e esquema:**
   ```
   # mariadb
   CREATE DATABASE zabbix CHARACTER SET utf8mb4 COLLATE utf8mb4_bin;
   CREATE USER 'zabbix'@'localhost' IDENTIFIED BY '<contrasinal BD Zabbix>';
   GRANT ALL PRIVILEGES ON zabbix.* TO 'zabbix'@'localhost';
   SET GLOBAL log_bin_trust_function_creators = 1;
   EXIT;
   # cd /usr/share/zabbix-server-mysql
   # zcat schema.sql.gz images.sql.gz data.sql.gz | mariadb zabbix
   # mariadb -e "SET GLOBAL log_bin_trust_function_creators = 0;"
   ```
2. **Servidor:** en `/etc/zabbix/zabbix_server.conf`, `DBPassword=<contrasinal BD Zabbix>`.
   ```
   # systemctl enable --now zabbix-server
   # systemctl status zabbix-server --no-pager
   ```
3. **Nginx:** `/etc/nginx/sites-available/zabbix` co **Anexo C**; quitar
   `default`, activalo e recargar.
4. **Asistente** en `http://10.10.20.11`: base de datos MySQL, `localhost`,
   `zabbix`, usuario `zabbix` e o seu contrasinal; nome do servidor
   `CastroCloud`; zona horaria Europe/Madrid. Se non pode gardar a
   configuración, descargala e copiala a `/usr/share/zabbix/conf/zabbix.conf.php`.
5. Entrar como `Admin` / `zabbix` e **cambiar o contrasinal** (Users → Admin).
6. **Axentes** (nos catro contedores), en `/etc/zabbix/zabbix_agent2.conf`:
   ```
   Server=10.10.20.11
   ServerActive=10.10.20.11
   Hostname=<nome do contedor, p. ex. ct-nextcloud>
   HostMetadata=castrocloud
   ```
   `systemctl restart zabbix-agent2`. En ct-zabbix, `Server=127.0.0.1,10.10.20.11`.
7. **Rexistro automático:** Alerts → Actions → **Autoregistration actions** →
   Create: condición *Host metadata contains `castrocloud`*; operacións *Add
   host*, *Add to host group* «Linux servers» e *Link template* «Linux by
   Zabbix agent».
8. **Comprobar:** Monitoring → Hosts: os catro en verde (ZBX) nun ou dous minutos.

## 10. Comprobación final

- [ ] VPN: entra en Proxmox e en OPNsense.
- [ ] Desde a consola dun contedor: `ping 1.1.1.1` e `apt update` funcionan.
- [ ] `dig nextcloud.castrocloud.lan @10.10.10.13` dá 10.10.10.11.
- [ ] LAM: `persoa1` no grupo `cliente-despacho-demo`.
- [ ] Nextcloud: `persoa1` entra co contrasinal do LDAP.
- [ ] WordPress: a entrada do Gantt publicada; a web vese desde fóra por HTTPS.
- [ ] Zabbix: os catro servidores en verde.
- [ ] Copia da configuración de OPNsense descargada.

---

## Anexo A · `/etc/nginx/sites-available/nextcloud`

Baseado no exemplo do manual de administración de Nextcloud.

```nginx
upstream php-handler {
    server unix:/run/php/php8.4-fpm.sock;
}

server {
    listen 80 default_server;
    server_name _;
    root /var/www/nextcloud;
    server_tokens off;

    client_max_body_size 512M;
    client_body_timeout 300s;
    fastcgi_buffers 64 4K;

    add_header Referrer-Policy                   "no-referrer"       always;
    add_header X-Content-Type-Options            "nosniff"           always;
    add_header X-Frame-Options                   "SAMEORIGIN"        always;
    add_header X-Permitted-Cross-Domain-Policies "none"              always;
    add_header X-Robots-Tag                      "noindex, nofollow" always;
    fastcgi_hide_header X-Powered-By;

    include mime.types;
    types {
        text/javascript mjs;
    }

    index index.php index.html /index.php$request_uri;

    location = / {
        if ( $http_user_agent ~ ^DavClnt ) {
            return 302 /remote.php/webdav/$is_args$args;
        }
    }

    location = /robots.txt { allow all; log_not_found off; access_log off; }

    location ^~ /.well-known {
        location = /.well-known/carddav { return 301 /remote.php/dav/; }
        location = /.well-known/caldav  { return 301 /remote.php/dav/; }
        location /.well-known/acme-challenge { try_files $uri $uri/ =404; }
        location /.well-known/pki-validation { try_files $uri $uri/ =404; }
        return 301 /index.php$request_uri;
    }

    location ~ ^/(?:build|tests|config|lib|3rdparty|templates|data)(?:$|/) { return 404; }
    location ~ ^/(?:\.|autotest|occ|issue|indie|db_|console)              { return 404; }

    location ~ \.php(?:$|/) {
        rewrite ^/(?!index|remote|public|cron|core\/ajax\/update|status|ocs\/v[12]|updater\/.+|ocs-provider\/.+|.+\/richdocumentscode(_arm64)?\/proxy) /index.php$request_uri;
        fastcgi_split_path_info ^(.+?\.php)(/.*)$;
        set $path_info $fastcgi_path_info;
        try_files $fastcgi_script_name =404;
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
        fastcgi_param PATH_INFO $path_info;
        fastcgi_param modHeadersAvailable true;
        fastcgi_param front_controller_active true;
        fastcgi_pass php-handler;
        fastcgi_intercept_errors on;
        fastcgi_request_buffering off;
        fastcgi_max_temp_file_size 0;
    }

    location ~ \.(?:css|js|mjs|svg|gif|ico|jpg|png|webp|wasm|tflite|map|ogg|flac)$ {
        try_files $uri /index.php$request_uri;
        access_log off;
    }

    location ~ \.(otf|woff2?)$ {
        try_files $uri /index.php$request_uri;
        expires 7d;
        access_log off;
    }

    location /remote { return 301 /remote.php$request_uri; }

    location / { try_files $uri $uri/ /index.php$request_uri; }
}
```

## Anexo B · `/etc/nginx/sites-available/wordpress`

HTTP para a rede interna e HTTPS para editar desde fóra, con límite de
intentos de acceso e XML-RPC pechado.

```nginx
# Como moito 10 peticións por minuto e IP á páxina de acceso
limit_req_zone $binary_remote_addr zone=acceso:1m rate=10r/m;

server {
    listen 80 default_server;
    listen 443 ssl default_server;
    ssl_certificate     /etc/ssl/certs/web.crt;
    ssl_certificate_key /etc/ssl/private/web.key;
    ssl_protocols       TLSv1.2 TLSv1.3;

    server_name _;
    root /var/www/wordpress;
    index index.php;
    server_tokens off;
    # Detrás da redirección de portos Nginx non sabe o porto público
    absolute_redirect off;
    client_max_body_size 64M;

    location / {
        try_files $uri $uri/ /index.php?$args;
    }

    location = /wp-login.php {
        limit_req zone=acceso burst=5 nodelay;
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php8.4-fpm.sock;
    }

    location ~ \.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php8.4-fpm.sock;
    }

    location ~* \.(?:css|js|png|jpe?g|gif|ico|svg|webp|woff2?)$ {
        expires 30d;
        access_log off;
    }

    location ~ /\.(?:ht|git) { deny all; }
    location = /xmlrpc.php   { deny all; }
}
```

## Anexo C · `/etc/nginx/sites-available/zabbix`

```nginx
server {
    listen 80 default_server;
    server_name _;
    root /usr/share/zabbix;
    index index.php;
    server_tokens off;

    location = /favicon.ico { log_not_found off; }

    location / {
        try_files $uri $uri/ =404;
    }

    location ~ ^/(api|conf|include|locale)/ {
        deny all;
        return 404;
    }

    location ~ [^/]\.php(/|$) {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php8.4-fpm.sock;
        fastcgi_param PHP_VALUE "max_execution_time=300
            post_max_size=16M
            max_input_time=300
            date.timezone=Europe/Madrid";
    }
}
```

Os tres anexos comprobáronse con `nginx -t` nos seus servidores.
