# Ayuda a otros a usar LhamsApp: monta un proxy TLS

Gracias por ayudar. Esta guía es para ti si tienes (o puedes alquilar) un
servidor en internet y quieres que personas en países que bloquean LhamsApp
(China, Irán, Rusia, Turkmenistán…) puedan seguir usándola.

## Qué hace

- Tu servidor se ve como **una página web normal** con su candado (HTTPS).
- La app de LhamsApp se conecta a tu página y, por dentro, sigue hasta los
  servidores de LhamsApp. Para la red de esa persona es una visita a tu web.
- **Tú no puedes leer nada**: los mensajes, llamadas y fotos van cerrados con un
  candado que solo abre LhamsApp (y además cifrados de punta a punta). Si alguien
  intentara abrirlos en tu servidor, la app lo nota y no se conecta.
- Solo deja pasar hacia LhamsApp. No sirve para navegar por otras webs, así que
  nadie lo puede usar para otra cosa.
- **No guarda las IP** de quien se conecta.

## Qué necesitas

1. Un **servidor Linux** con IP pública, FUERA del país censurado (un VPS
   pequeño: 1 CPU y 1 GB de RAM sobran para cientos de personas). Ubuntu 22.04 o
   24.04, o Debian 12.
2. Un **dominio o subdominio** tuyo (por ejemplo `fotos.tudominio.org`). Mejor
   un nombre que no diga «proxy» ni «LhamsApp».
3. En tu DNS, un registro **A** de ese nombre con la IP del servidor (si usas
   Cloudflare, con la nube **gris**: sin su proxy).
4. Los puertos **80 y 443** abiertos (en el firewall del proveedor también).
   Nada más debe usar esos puertos en el servidor.

## Instalación (un comando)

Baja este repositorio al servidor y entra en su carpeta:

```sh
git clone https://github.com/djempsly/lhamsapp-proxy-tls.git
cd lhamsapp-proxy-tls
```

Y corre:

```sh
sudo ./install.sh fotos.tudominio.org tu@correo.org
```

El correo es opcional (Let's Encrypt te avisa si el certificado tuviera
problemas). El instalador:

- instala Docker si no lo tienes;
- comprueba que tu dominio apunta a este servidor y que los puertos están libres;
- saca el certificado gratuito de Let's Encrypt;
- levanta el proxy (se reinicia solo y renueva el certificado solo);
- te da el **enlace para compartir**.

Al terminar verás algo como:

```
https://lhamsapp.com/proxy?type=tls&server=fotos.tudominio.org&port=443
```

## Cómo compartir el enlace

- Mándalo **en privado** a quien lo necesite (un chat cifrado, en persona). No lo
  publiques en canales abiertos: si el censor lo ve, bloquea tu servidor.
- La persona lo abre en el teléfono: LhamsApp le pregunta si quiere usarlo (nunca
  se activa solo). También puede ir a Ajustes → Datos y almacenamiento → Proxy →
  + → TLS y escribir tu dominio.
- Volver a ver el enlace: `./install.sh --link`.

Consejo: cambia la página de fachada (`site/index.html`) por algo tuyo (un blog,
una página personal). Mientras más se parezca a una web de verdad, mejor.

## Actualizar

Cuando LhamsApp publique una versión nueva del paquete (por ejemplo, un dominio
nuevo en la lista), reemplaza los archivos de la carpeta **sin borrar `data/` ni
`.env`** y corre:

```sh
sudo ./install.sh --update
```

## Apagar

- Apagar (guarda el certificado): `sudo ./install.sh --stop`
- Volver a encenderlo: `sudo ./install.sh --update`
- Quitarlo del todo (contenedores, imágenes y certificado):
  `sudo ./install.sh --uninstall` y después borra la carpeta.

## Preguntas

**¿Me puede traer problemas?** Tu servidor solo reenvía tráfico cifrado hacia
LhamsApp. No ves ni guardas nada. Aun así, infórmate de las reglas de tu
proveedor y de tu país.

**¿Cuánto tráfico gasta?** Mensajes casi nada; fotos y videos sí. Revisa el
límite mensual de tu VPS. Si se llena mucho, puedes bajar los límites en
`nginx/nginx.conf` (`limit_conn`).

**¿Y las llamadas y los avisos?** La conexión de la llamada pasa por tu proxy; el
audio y el video van por otra vía. Los avisos con la app cerrada dependen de
Google o de ntfy, no de tu proxy.

**No funciona.** Mira `sudo docker compose -p lhproxytls ps` (debe decir
`healthy`) y que `https://tu-dominio` muestre la página de fachada en un
navegador.

---

### Para quien mantiene el paquete (detalles técnicos)

- `docker-compose.yml`: `nginx` (nginxinc/nginx-unprivileged, sin root, solo
  lectura, `cap_drop: ALL`) y `certbot` (perfil `letsencrypt`), imágenes fijadas
  por digest, reinicio automático, logs locales de 1 MB.
- `nginx/nginx.conf`: `stream` termina el TLS de fuera (puerto 8443 del
  contenedor = 443 del VPS), `ssl_preread` lee el SNI del TLS de dentro y lo
  busca en `nginx/allowlist.conf`; sin SNI → web de fachada; otro nombre → corta.
  `access_log off`, `error_log emerg`, `limit_conn` por IP (128) y total (8000).
- `nginx/allowlist.conf`: la lista blanca (nombres exactos), incluido el host
  exacto de la cuenta de R2 de las subidas prefirmadas. Si LhamsApp estrena un
  dominio, se agrega ahí y los voluntarios corren `./install.sh --update`.
- Modo de prueba (sin internet ni certificados reales):
  `LHAMSAPP_APP_DIR=<copia de la app> deploy/proxy-tls/test/run-e2e.sh` con el
  backend de desarrollo en `:4000`. Ver `docs/design/proxy-tls-2026-12.md` de la app.

## Seguridad del paquete

- `nginx` sin root, sistema de archivos de solo lectura, sin capacidades
  (`cap_drop: ALL`, `no-new-privileges`), imágenes fijadas por digest.
- Lista blanca de destinos exactos en `nginx/allowlist.conf`: cualquier otro
  nombre se corta. Sin `access_log`: no se guardan IPs.
- Este repositorio no contiene ninguna llave, contraseña ni dato de usuarios.
  ¿Encontraste un problema de seguridad? Escríbenos a security@lhamsapp.com
  (ver SECURITY.md); por favor no lo publiques antes.

## Licencia

MIT. Ver LICENSE.
