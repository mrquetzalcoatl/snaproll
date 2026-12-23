# Distribución Ad Hoc de SnapRoll (instalación desde tu web)

Un `.ipa` **no se instala como un `.apk`**: Safari solo lo descarga. Para que se instale con
un toque desde tu página se necesita:

1. IPA **firmado** con certificado `Apple Distribution` + perfil **Ad Hoc** que incluya el UDID de cada iPhone.
2. Archivo `manifest.plist` servido por **HTTPS**.
3. Enlace `itms-services://?action=downloadmanifest&url=...` en tu página.

## Paso 1 — Cuenta Apple Developer (~US$99/año)

- Date de alta en https://developer.apple.com/programs/ (individual; se hace desde el navegador, sin Mac).
- Necesitas un número de teléfono que reciba el código SMS/llamada de Apple y una
  tarjeta de débito con compras internacionales habilitadas.

## Paso 2 — Registrar los iPhones (UDID)

En https://developer.apple.com/account/resources/devices/list agrega cada iPhone de tus
compañeros (`+` → nombre + UDID). Límite: 100 dispositivos por año de membresía.

Cómo sacar el UDID sin Mac:
- Conecta el iPhone por USB al PC con iTunes abierto → clic en el ícono del dispositivo →
  se muestra el **UDID** (o *Identificador de dispositivo*); cópialo.
- O desde el propio iPhone abre una página `UDID.mobileconfig` generada por ti que devuelve el UDID.

## Paso 3 — Certificado y perfil Ad Hoc

1. **Certificado:** en https://developer.apple.com/account/resources/certificates/list → `+` →
   **Apple Distribution**. Te pedirá un CSR: genéralo en tu PC con OpenSSL
   (`openssl req -new -newkey rsa:2048 -nodes -keyout snaproll.key -out snaproll.csr`)
   y sube `snaproll.csr`. Descarga el `.cer` y conviértelo a `.p12`:
   ```
   openssl x509 -in appleDistribution.cer -inform DER -out cert.pem
   openssl pkcs12 -export -inkey snaproll.key -in cert.pem -out dist.p12 -passout pass:TU_CLAVE
   ```
2. **App ID:** en https://developer.apple.com/account/resources/identifiers/list → `+` →
   **App IDs** → tipo *App* → Bundle ID explícito: `com.itsupport.snaproll`.
3. **Perfil Ad Hoc:** en https://developer.apple.com/account/resources/profiles/list → `+` →
   **Ad Hoc** → App ID `com.itsupport.snaproll` → certificado `Apple Distribution` →
   marca los iPhones registrados → descarga el `.mobileprovision`.

## Paso 4 — Secrets de GitHub

En tu repositorio **Settings → Secrets and variables → Actions → New repository secret**:

| Secret | Valor |
|---|---|
| `DIST_CERT_P12` | `dist.p12` en base64: `[Convert]::ToBase64String([IO.File]::ReadAllBytes('dist.p12'))` |
| `DIST_CERT_PASSWORD` | La clave usada al exportar el `.p12` |
| `ADHOC_PROVISION` | El `.mobileprovision` en base64 (mismo comando) |
| `PUBLIC_IPA_URL` | URL pública HTTPS donde subirás `SnapRoll.ipa`, ej. `https://app.mrquetzalstudio.com/ipa/SnapRoll.ipa` |

Luego: **Actions → Build iOS Ad Hoc (OTA) → Run workflow**.
Descarga el artefacto `snaproll-adhoc-ota`: trae `SnapRoll.ipa` (firmado) y `manifest.plist`
(ya con tu URL y versión correctos).

## Paso 5 — Publicar en tu web

Sube **por HTTPS** a tu hosting:
- `SnapRoll.ipa` a la URL configurada en `PUBLIC_IPA_URL`
- `manifest.plist` al mismo directorio
- `index.html` de esta carpeta (cambia `TU-DOMINIO` por tu dominio)

Configura el servidor para servir `.ipa` como `application/octet-stream` y `.plist` como
`application/xml` (la mayoría de los hostings ya lo hacen).

Abre `index.html` desde Safari en un iPhone registrado → **Instalar SnapRoll** →
**Ajustes → General → VPN y administración de dispositivos → Confiar**.

## Renovación

- El perfil Ad Hoc y la firma duran **1 año** (o hasta que venza la membresía Apple).
- Para agregar un trabajador nuevo: registras su UDID, generas un nuevo `.mobileprovision`,
  actualizas el secret `ADHOC_PROVISION` y vuelves a correr el workflow.
- Al salir una versión nueva de la app: corres el workflow y reemplazas `SnapRoll.ipa` y
  `manifest.plist` en tu web; a los trabajadores les aparecerá la actualización al abrir el link.
