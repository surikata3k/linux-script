# linux-script

[![CI](https://github.com/surikata3k/linux-script/actions/workflows/ci.yml/badge.svg)](https://github.com/surikata3k/linux-script/actions/workflows/ci.yml)

Scripts de configuración inicial que se descargan y ejecutan con un solo comando.

| Script | Sistema | Qué hace |
| --- | --- | --- |
| [`install.sh`](#installsh-debian) | Debian (servidor) | Nombre del equipo, usuario en sudo, SSH, red IPv4, DNS, GRUB, IP en la pantalla de login y prompt de root en rojo. |
| [`ubuntu-desktop.sh`](#ubuntu-desktopsh-ubuntu-desktop) | Ubuntu Desktop 24.04 y 26.04 | Nombre del equipo, aplicaciones (VS Code, Brave, herramientas de máquina virtual…), cortafuegos y ajustes de GNOME: tema oscuro con acento teal, fondo menta, dock y terminal Dracula. |
| [`postclone.sh`](#postclonesh-vm-clonadas-en-vmware) | Ubuntu Desktop, Ubuntu Server y Debian (VM de VMware) | Para después de clonar una VM: nombre, nueva identidad (machine-id y claves SSH), mDNS, IP fija, SSH sin root, IP en la pantalla de login, prompt de root en rojo y apagar sin iniciar sesión. |

Los dos funcionan igual: primero hacen todas las preguntas con menús (escribe los números para
marcar o desmarcar, `t` para todos, `n` para ninguno, Intro para continuar o `q` para salir),
muestran un resumen, piden confirmación y después trabajan solos. Sin terminal interactiva
aplican las opciones marcadas por defecto. Antes de modificar un fichero de configuración
guardan una copia como `fichero.bak-FECHA`.

## Versiones

Cada versión publicada se puede descargar desde
[Releases](https://github.com/surikata3k/linux-script/releases):

- **Última versión publicada** (recomendado):
  `https://github.com/surikata3k/linux-script/releases/latest/download/<script>`
- **Una versión concreta**, que no cambia aunque se modifiquen los scripts (útil para que en
  clase todo el mundo ejecute lo mismo):
  `https://github.com/surikata3k/linux-script/releases/download/v1.0.0/<script>`
- **Versión en desarrollo** (rama `main`):
  `https://raw.githubusercontent.com/surikata3k/linux-script/main/<script>`

Para publicar una versión nueva basta con crear y subir una etiqueta (`git tag v1.1.0 && git push
origin v1.1.0`): GitHub crea la versión con los scripts adjuntos.

## Registro

Cada ejecución guarda todo lo que muestra (desde que se confirma) en
`/var/log/linux-script/<script>-FECHA.log`, para poder ver después qué ha pasado si algo falla.

---

## `install.sh` (Debian)

Primero ejecuta `apt update` y después muestra un menú con todos los cambios (todos marcados por
defecto excepto reiniciar). Sin terminal interactiva aplica los cambios marcados por defecto
excepto los que necesitan una respuesta: la configuración de red, los servidores DNS y el
usuario de sudo.

Cambios disponibles:

- Pregunta el nombre del equipo (Intro mantiene el actual), lo cambia y lo añade a `/etc/hosts`
  como `127.0.1.1  nombre.home.arpa nombre`.
- Pregunta qué usuario añadir al grupo `sudo`. Propone el primer usuario con carpeta en `/home`
  (pulsa Intro para aceptarlo, escribe otro nombre o `-` para no añadir ninguno).
- Instala `openssh-server`, `curl`, `sudo` y `git` (cada paquete se puede elegir por separado).
- Activa y arranca el servicio SSH.
- Configura las interfaces de red IPv4 en `/etc/network/interfaces` (ifupdown): para cada
  interfaz física elige DHCP, manual (IP/prefijo y puerta de enlace opcional) o desactivada.
  Se conserva lo demás que hubiera en el fichero (otras interfaces como puentes o VLAN,
  configuración IPv6...). Los cambios se aplican al reiniciar el equipo. El resumen avisa si
  ninguna interfaz queda configurada o si desactivas la que ahora da salida a Internet. Si el
  sistema no usa ifupdown (por ejemplo, gestiona la red con NetworkManager o netplan), no se
  modifica nada.
- Desactiva el DNS del DHCP añadiendo `nohook resolv.conf` a `/etc/dhcpcd.conf`, para que el
  cliente DHCP (dhcpcd) no sobrescriba `/etc/resolv.conf`.
- Configura los servidores DNS de `/etc/resolv.conf` (propone `1.1.1.1`; se pueden poner varios
  separados por espacios). Conserva las líneas `search`, `domain` y `options`.
- Pone `GRUB_TIMEOUT=0` en `/etc/default/grub` y ejecuta `update-grub`.
- Añade `IP: \4` a `/etc/issue` para que la pantalla de login de la consola muestre la IPv4 del equipo.
- Pone el prompt de `root` en rojo (en `/root/.bashrc`; se puede ejecutar varias veces sin duplicarlo).
- Reinicia el equipo al terminar (siempre es la última opción y no está marcada por defecto;
  espera 5 segundos y se puede cancelar con Ctrl+C).

### Uso

En una instalación nueva de Debian puede que `sudo` y `curl` aún no estén instalados, así que
lo más seguro es hacerse root con `su -` y usar `wget`, que viene por defecto (con `su` sin
guion también funciona: el script añade `/usr/sbin` y `/sbin` al `PATH`):

```bash
su -
wget -qO- https://github.com/surikata3k/linux-script/releases/latest/download/install.sh | bash
```

Si prefieres revisarlo antes de ejecutarlo:

```bash
wget https://github.com/surikata3k/linux-script/releases/latest/download/install.sh
less install.sh
bash install.sh   # como root
```

Al terminar, abre una nueva sesión de root (o ejecuta `source /root/.bashrc`) para ver el prompt en rojo.

---

## `ubuntu-desktop.sh` (Ubuntu Desktop)

Pensado para un Ubuntu Desktop recién instalado (24.04 o 26.04). Ejecútalo con `sudo` desde la
sesión gráfica del usuario:

```bash
wget -qO- https://github.com/surikata3k/linux-script/releases/latest/download/ubuntu-desktop.sh | sudo bash
```

Al empezar hace todas las preguntas y después trabaja solo:

1. **Nombre del equipo** (Intro mantiene el actual). Se añade a `/etc/hosts` como `nombre.home.arpa`.
2. **Aplicaciones y paquetes** a instalar: `openssh-server`, `curl`, `git`, `vim`, `htop`,
   `build-essential`, `gnome-tweaks`, `gnome-shell-extension-manager`, **Visual Studio Code** y
   **Brave** (desde sus repositorios apt oficiales, así se actualizan con `apt upgrade`) y
   **Flatpak** con Flathub.
   Las **herramientas de máquina virtual** solo se marcan si el equipo es una máquina virtual
   de ese tipo (se detecta con `systemd-detect-virt`):
   - VMware: `open-vm-tools` y `open-vm-tools-desktop`.
   - KVM/QEMU/Proxmox: `spice-vdagent` y `qemu-guest-agent`.
   - VirtualBox: `virtualbox-guest-x11`.
3. **Cambios de configuración**:
   - Actualizar el sistema (`apt full-upgrade` y `autoremove`; `needrestart` reinicia los
     servicios sin preguntar).
   - Activar el servicio SSH y el cortafuegos `ufw` (permitiendo SSH).
   - Ajustes de GNOME: tema oscuro, color de acento **teal** (en las aplicaciones GTK3 e iconos
     se usa la variante de Yaru más parecida, `prussiangreen`, si existe), fondo de pantalla de
     color sólido menta (`#98D8C8`; se puede cambiar con `sudo COLOR_FONDO="#8FD3C1" bash`),
     porcentaje de batería, día de la semana en el reloj y ventanas nuevas centradas.
   - Dock: en la parte inferior con iconos de 26 px, fija la terminal, VS Code y Brave (de apt o
     snap), quita Firefox, App Center y Ayuda, y pone el botón de mostrar aplicaciones al
     principio (a la izquierda); al hacer clic en un icono se minimiza la ventana.
   - Terminal: tema **Dracula** y fuente monoespaciada del sistema de tamaño 12 (Ptyxis en
     Ubuntu 25.10+, gnome-terminal en 24.04).
   - Prompt de `root` en rojo.
   - Reiniciar al terminar (no marcado por defecto).

### Cómo se aplican los ajustes del escritorio

- Se guardan en la base de datos de sistema de dconf (`/etc/dconf/db/local.d/50-linux-script-*`,
  activada en `/etc/dconf/profile/user`). Son los valores **por defecto para todos los usuarios**,
  también los que se creen después, y tienen prioridad sobre los valores por defecto de Ubuntu.
  Cada usuario puede cambiarlos luego desde la configuración.
- Además se aplican al momento al usuario que ha ejecutado `sudo` si tiene la sesión gráfica
  abierta (así también cambia su terminal, que ya tiene un perfil propio si la ha abierto).
- Solo se fijan en el dock las aplicaciones que estén instaladas.

---

## `postclone.sh` (VM clonadas en VMware)

Para una VM de Ubuntu Desktop, Ubuntu Server o Debian recién clonada con VMware Workstation.
Los mensajes del script están en catalán. Sin argumentos muestra un menú (con `whiptail`, o con
preguntas `s/n` si no está instalado) con todo marcado:

```bash
wget -qO- https://raw.githubusercontent.com/surikata3k/linux-script/main/postclone.sh | sudo bash
```

También se puede ejecutar sin preguntas indicando las opciones después de `bash -s --`:

```bash
wget -qO- https://raw.githubusercontent.com/surikata3k/linux-script/main/postclone.sh | sudo bash -s -- -n web01 --tot
```

| Opción | Qué hace |
| --- | --- |
| `-n`, `--nom NOMBRE` | Cambia el nombre (`hostnamectl` y `127.0.1.1` en `/etc/hosts`; en Ubuntu Server evita que cloud-init lo deshaga). |
| `--identitat` | Regenera `/etc/machine-id` y las claves SSH del servidor y renueva el DHCP. Los clones comparten machine-id, y con systemd-networkd piden la **misma IP** que la VM original. |
| `--mdns` | Instala `avahi-daemon` y `libnss-mdns`: la VM es accesible como `nombre.local` (Windows 11 lo resuelve de serie). |
| `--ip-fixa` | Fija como estática la IP, puerta de enlace y DNS actuales del DHCP (en el menú se pueden cambiar). Usa NetworkManager, netplan o ifupdown según el sistema. |
| `--no-root-ssh` | `PermitRootLogin no` en `/etc/ssh/sshd_config.d/00-postclone.conf`. |
| `--root-vermell` | Prompt de `root` en rojo (en `/root/.bashrc`, sin duplicarlo). |
| `--ssh` | Instala y activa `openssh-server`. |
| `--issue` | Muestra el nombre y la IPv4 (`\n`, `\4`) en la pantalla de login de la consola. |
| `--apagar` | Apagar sin iniciar sesión: instala `open-vm-tools` (*VM > Power > Shut Down Guest*), Ctrl+Alt+Supr apaga (en VMware se envía con Ctrl+Alt+Insert) y el botón de encendido apaga. |
| `-a`, `--tot` | Todo lo anterior (el nombre solo si se indica `-n`). |

Las copias de seguridad de los ficheros que cambia se guardan en `/var/backups/postclone/FECHA/`.
En la red NAT de VMware (VMnet8) el DHCP reparte `.128`–`.254`: para una IP fija es mejor
escoger una entre `.3` y `.127` (el menú avisa).

---

## Desarrollo

```
src/comun.sh            código común (mensajes, menús, nombre del equipo, apt, registro...)
src/install.sh          fuente de install.sh
src/ubuntu-desktop.sh   fuente de ubuntu-desktop.sh
src/postclone.sh        fuente de postclone.sh (no usa comun.sh)
build.sh                genera install.sh, ubuntu-desktop.sh y postclone.sh en la raíz
tests/                  pruebas
.github/workflows/      CI y publicación de versiones
```

- **No edites `install.sh`, `ubuntu-desktop.sh` ni `postclone.sh` de la raíz**: se generan. Edita `src/` y ejecuta
  `./build.sh`, que sustituye la línea `# @incluir comun.sh` por el código común. Los scripts
  generados son un único fichero para que se puedan ejecutar con `wget ... | bash`.
- **Pruebas**: `bash tests/run.sh`. Las que necesitan algo que no está instalado (dconf y los
  esquemas de GNOME, conexión a Internet, `script`) se omiten.
- **CI** (GitHub Actions), en cada push a `main`:
  - comprueba que los scripts generados están al día, la sintaxis y `shellcheck`;
  - ejecuta las pruebas en Ubuntu 24.04 y 26.04;
  - ejecuta los scripts completos sin terminal en contenedores (Ubuntu 24.04 y 26.04 para
    `ubuntu-desktop.sh`, Debian 13 para `install.sh`) y comprueba el resultado.

### Personalizar

- `install.sh`: listas `TAREAS` y `SELECCION` (un paquete se añade como `pkg:nombre`).
- `ubuntu-desktop.sh`: listas `APLICACIONES` / `SEL_APLICACIONES` y `TAREAS` / `SEL_TAREAS`;
  ajustes del escritorio en `AJUSTES_GNOME` y `AJUSTES_DOCK` (`ruta|clave|valor|descripción`), y
  `DOCK_QUITAR` / `aplicaciones_a_fijar` para el dock. Para saber qué ruta y clave corresponden a
  una opción, ejecuta `dconf watch /` y cámbiala desde la configuración de GNOME.
- Para añadir una tarea, crea una función y llámala desde `principal()` con `si_marcada`.

## Licencia

[MIT](LICENSE)
