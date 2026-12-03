# linux-script

Scripts de configuración inicial que se descargan y ejecutan con un solo comando:

- `install.sh`: Debian (servidor).
- `ubuntu-desktop.sh`: Ubuntu Desktop recién instalado (ver [Ubuntu Desktop](#ubuntu-desktop)).
- `ubuntu-setup.sh`: Ubuntu 26.04 Desktop, versión sencilla sin menús (ver [Ubuntu Desktop (`ubuntu-setup.sh`)](#ubuntu-desktop-ubuntu-setupsh)).

## Qué hace

Primero ejecuta `apt update`. Después muestra un menú con todos los cambios (todos marcados por
defecto) para que elijas cuáles aplicar: escribe los números para marcarlos o desmarcarlos,
`t` para todos, `n` para ninguno, Intro para continuar o `q` para salir. Antes de aplicar nada
muestra un resumen y pide confirmación. Sin terminal interactiva, aplica todos los cambios
excepto la configuración de red.

Antes de modificar un fichero de configuración guarda una copia como `fichero.bak-FECHA`.

Cambios disponibles:

- Pregunta el nombre del equipo (Intro mantiene el actual), lo cambia y lo añade a `/etc/hosts`
  como `127.0.1.1  nombre.home.arpa nombre`.
- Pregunta qué usuario añadir al grupo `sudo`. Propone el primer usuario con carpeta en `/home`
  (pulsa Intro para aceptarlo, escribe otro nombre o `-` para no añadir ninguno).
  Sin terminal interactiva, usa el usuario propuesto.
- Instala `openssh-server`, `curl`, `sudo` y `git` (cada paquete se puede elegir por separado).
- Activa y arranca el servicio SSH.
- Configura las interfaces de red IPv4 en `/etc/network/interfaces` (ifupdown): para cada
  interfaz física elige DHCP, manual (IP/prefijo y puerta de enlace opcional) o desactivada.
  El fichero se reescribe entero y los cambios se aplican al reiniciar el equipo.
- Desactiva el DNS del DHCP añadiendo `nohook resolv.conf` a `/etc/dhcpcd.conf`, para que el
  cliente DHCP (dhcpcd) no sobrescriba `/etc/resolv.conf`.
- Configura los servidores DNS de `/etc/resolv.conf` (propone `1.1.1.1`; se pueden poner varios
  separados por espacios). Conserva las líneas `search`, `domain` y `options`.
- Pone `GRUB_TIMEOUT=0` en `/etc/default/grub` y ejecuta `update-grub`.
- Añade `IP: \4` a `/etc/issue` para que la pantalla de login de la consola muestre la IPv4 del equipo.
- Pone el prompt de `root` en rojo (en `/root/.bashrc`; se puede ejecutar varias veces sin duplicarlo).
- Reinicia el equipo al terminar (siempre es la última opción y no está marcada por defecto;
  espera 5 segundos y se puede cancelar con Ctrl+C).

## Uso

En una instalación nueva de Debian puede que `sudo` y `curl` aún no estén instalados, así que
lo más seguro es hacerse root con `su -` y usar `wget`, que viene por defecto:

```bash
su -
wget -qO- https://raw.githubusercontent.com/surikata3k/linux-script/main/install.sh | bash
```

Si ya tienes `sudo` y `curl`:

```bash
curl -fsSL https://raw.githubusercontent.com/surikata3k/linux-script/main/install.sh | sudo bash
```

Si prefieres revisarlo antes de ejecutarlo:

```bash
wget https://raw.githubusercontent.com/surikata3k/linux-script/main/install.sh
less install.sh
bash install.sh   # como root
```

Al terminar, abre una nueva sesión de root (o ejecuta `source /root/.bashrc`) para ver el prompt en rojo.

## Personalizar

- Para añadir o quitar paquetes o tareas, edita las listas `TAREAS` y `SELECCION` (sección «Menú de selección») de `install.sh`; un paquete se añade como `pkg:nombre`.
- Para añadir otras tareas, crea una función y llámala desde `principal()`.

---

## Ubuntu Desktop

`ubuntu-desktop.sh` está pensado para un Ubuntu Desktop recién instalado (probado con los
esquemas de Ubuntu 26.04; también contempla la 24.04). Ejecútalo con `sudo` desde la sesión
gráfica del usuario:

```bash
wget -qO- https://raw.githubusercontent.com/surikata3k/linux-script/main/ubuntu-desktop.sh | sudo bash
```

Al empezar hace todas las preguntas y después trabaja solo:

1. **Nombre del equipo** (Intro mantiene el actual). Se añade a `/etc/hosts` como `nombre.home.arpa`.
2. **Aplicaciones y paquetes** a instalar (todos marcados por defecto):
   `openssh-server`, `open-vm-tools`, `open-vm-tools-desktop`, `curl`, `git`, `vim`, `htop`,
   `build-essential`, `gnome-tweaks`, `gnome-shell-extension-manager`, **Visual Studio Code** y
   **Brave** (desde sus repositorios apt oficiales, así se actualizan con `apt upgrade`) y
   **Flatpak** con Flathub.
3. **Cambios de configuración**:
   - Actualizar el sistema (`apt full-upgrade` y `autoremove`).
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

Los menús funcionan como en `install.sh`: escribe los números para marcar o desmarcar, `t` para
todos, `n` para ninguno, Intro para continuar o `q` para salir. Antes de aplicar nada muestra un
resumen y pide confirmación. Sin terminal interactiva aplica lo marcado por defecto.

### Cómo se aplican los ajustes del escritorio

- Se guardan en la base de datos de sistema de dconf (`/etc/dconf/db/local.d/50-linux-script-*`,
  activada en `/etc/dconf/profile/user`). Son los valores **por defecto para todos los usuarios**,
  también los que se creen después, y tienen prioridad sobre los valores por defecto de Ubuntu.
  Cada usuario puede cambiarlos luego desde la configuración.
- Además se aplican al momento al usuario que ha ejecutado `sudo` si tiene la sesión gráfica
  abierta (así también cambia su terminal, que ya tiene un perfil propio si la ha abierto).
- Solo se fijan en el dock las aplicaciones que estén instaladas.

### Personalizar

- Paquetes y aplicaciones: listas `APLICACIONES` y `SEL_APLICACIONES` (un paquete de apt se añade
  como `pkg:nombre`). Cambios de configuración: listas `TAREAS` y `SEL_TAREAS`.
- Ajustes del escritorio: listas `AJUSTES_GNOME` y `AJUSTES_DOCK` (`ruta|clave|valor|descripción`),
  y `DOCK_QUITAR` / `aplicaciones_a_fijar` para el dock. Para saber qué ruta y clave corresponden a
  una opción, ejecuta `dconf watch /` y cámbiala desde la configuración de GNOME.

---

## Ubuntu Desktop (`ubuntu-setup.sh`)

Script pensado para una instalación limpia de **Ubuntu 26.04 Desktop** (sin drivers NVIDIA).

### Qué configura

- **Herramientas CLI:** `git`, `curl`, `tmux`, `htop`, `btop`.
- **Aplicaciones de escritorio (repositorios APT oficiales):** Brave Browser (`brave-browser`) y Visual Studio Code (`code`).
- **GNOME:**
  - Modo oscuro (`prefer-dark`) y color de acento **Teal**.
  - Dock en la parte inferior (`BOTTOM`) con tamaño de iconos `26`.
  - Fondo de pantalla sólido color menta (`#98D8C8` por defecto).

### Uso

Ejecútalo desde una terminal dentro de tu sesión de escritorio (sin `sudo`; el script lo pedirá cuando haga falta):

```bash
curl -fsSL https://raw.githubusercontent.com/surikata3k/linux-script/main/ubuntu-setup.sh | bash
```

Para usar otro tono de menta sin editar el archivo:

```bash
curl -fsSL https://raw.githubusercontent.com/surikata3k/linux-script/main/ubuntu-setup.sh | MINT_COLOR="#8FD3C1" bash
```
