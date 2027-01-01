# The superterm control CLI / La CLI de control de superterm

On GNU/Linux and macOS, every superterm session has been a server from the
moment it starts since 3.0: the visible terminal is just the first attached
client. This document describes the command-line interface that drives those
sessions from any other shell. **Every control command and its documented
long command-local options are accepted in English and in Spanish**;
command/topic names and long options ignore case and accents. Short options
are exact and case-sensitive. Historical startup flags keep the exact
spelling shown by `superterm --help startup`. Messages follow the
`[ui] language` setting (or `LANG` when no configuration exists yet).
Root administration of the optional dedicated OpenSSH TCP entry on GNU/Linux
and macOS is documented separately in [SSH_SERVER.md](SSH_SERVER.md).

La versión en español está en la segunda mitad de este documento.

## Live contextual reference / Referencia contextual integrada

The executable carries a navigable, complete reference generated from one
help implementation. Start at the index and request only the page you need:

```sh
superterm --help
superterm --help startup
superterm --help targets
superterm --help sessions
superterm --help panes
superterm --help windows
superterm --help ssh
superterm --help ssh-server
superterm --help reference
superterm --help all
```

`superterm help TOPIC` and `superterm COMMAND --help` reach the same command
pages. Spanish aliases work too, for example `superterm --ayuda sesiones` and
`superterm enviar --ayuda`; `-h` and the quoted form `'-?'` are short aliases
for `--help`. `--help all` emits the entire deterministic
reference for people and scripts. Help needs no live session or
root privileges, has no ANSI control sequences or side effects, and an unknown
topic is a usage error (exit code 2) instead of a guessed page.

El ejecutable contiene esa misma referencia navegable en español. Empieza con
`superterm --ayuda`, consulta una página con `superterm --ayuda TEMA` o
`superterm ORDEN --ayuda`, y usa `superterm --ayuda todo` para obtenerla
completa en una salida estable, sin abrir el IDE ni modificar estado.

---

## English

### Targets

```
SESSION            one live session; pane commands use its focused pane
SESSION:PANE       canonical pane form: 1-based index or unique title text
SESSION.PANE       legacy pane separator; prefer the unambiguous colon
.                  the only live session (its focused pane by default)
.:PANE             one pane of the only live session
.PANE or :PANE     legacy shorthand for .:PANE
```

Session resolution tries the exact name, its sanitized form, a unique
case-insensitive name and finally a unique case-insensitive prefix. `.` is
valid only when exactly one session is live. `PANE` is the 1-based number in
the window title or a unique case- and accent-insensitive title substring.

The colon form is canonical and unambiguous. For compatibility,
`SESSION.PANE` is still accepted: an existing whole dotted session name wins;
otherwise the last dot separates the pane.

`kill` always requires the session name. `send`, `capture` and the window
commands always require an explicit target (`.` counts as explicit).

### Which tab does a command target?

Pane commands use the [selected tab](TABS.md). Pane numbers start at 1
on each tab. For example, `superterm capture work:1` reads pane 1 on the
tab currently selected in session `work`. Switching tabs can change which
program that address reaches. This also applies to `send`, `new`, `focus`
and window operations.

The CLI has no tab selector. Check `superterm list work` before sending
input. Another viewer can still switch tabs between commands. Give
automation a separate session when it needs a stable target. Session
operations such as `attach`, `rename-session` and `kill` apply to the
entire session.

### Sessions

```
superterm list [SESSION]         sessions table, or pane details of one
superterm attach [SESSION]       attach the interactive terminal
superterm upgrade SESSION        replace a running GNU/Linux server in place
superterm kill SESSION           terminate a session and its programs
superterm rename-session SESSION NEW_NAME
                                 rename a live session
superterm --session NAME         name the session created at launch
superterm --profile PROFILE [--session NAME]
                                 create a separate session from a profile
```

For example, `superterm --profile fleet --session review` opens a new
workspace without the startup picker. It leaves existing sessions and the
default profile alone. An explicit session name must be free. Omit it for an
automatically chosen name. Missing or disabled profiles fail before launch.
Each saved SSH window starts its own connection and uses its own command.
To rejoin an existing remote SuperTerm workspace, save the full command,
for example `ssh -t host superterm attach build`, or specify
`postconnect=superterm attach build` on a pane of an SSH class.

### Upgrade a running server on GNU/Linux

Install the new executable by atomic replacement at the original path.
Then run `superterm upgrade work` for the exact session named `work`.
You may run it in one of its panes. The server keeps its PID, all tabs,
terminal devices, SSH connections, scrollback and attached clients. Existing
viewers keep their original code until they detach and reattach. Repeating
the command with the same executable does nothing.

Both server builds must support the same upgrade format. Published releases
through 5.2.17 lack this feature. Leave those sessions running. There is no
automatic restart or forced migration. The daemon checks the new executable
against the invoking binary, rehearses the restore in a child, then replaces
its own image. It retains the old executable for recovery if loading fails.
The checkpoint uses a sealed anonymous memory file, limited to 512 MiB.
The server pauses I/O during the transfer. Finish any drag, pending login,
tab switch or history transfer and retry if busy. A missing confirmation
means the outcome is unknown. Check the session before retrying.

Use the installed executable when issuing the request: a separate build-tree
copy can be refused even if its bytes are identical. An administrator may
install the file; the session's account issues `upgrade`, without `sudo`.
See [the full live-upgrade guide](LIVE_UPGRADE.md) for return codes, SSH
continuity, compatibility and the validation record.

`list` prints NAME, PROFILE, PANES, CLIENTS and CREATED. PANES counts
windows on the selected tab. With a session argument it lists that tab's
windows with their index, title, type (`local`/`ssh`/`command`),
target (`user@host`), the live running command, terminal size, scrollback
lines and flags (`*` focused, `M` minimized, `Z` zoomed, `!` dead).

`rename-session` changes the identity of the workspace, not a pane title. The
name is what `attach` connects to and what the first half of every `TARGET`
refers to, so after renaming `build` to `nightly` the pane addressed as
`build:2` is addressed as `nightly:2`.

It is safe on a session with clients attached. The name is carried by three
things at once -- the socket clients connect through, the sidecar that
describes the session, and the lock that stops two sessions sharing a name --
and all three move together, the new name being taken before the old one is
released so nothing can claim either in between. Attached clients are told and
follow; nothing is interrupted and no program notices.

The name is reduced to `[A-Za-z0-9._-]`, any other character becoming `-`, and
cut at 64 characters; the reply states the name that was actually settled on.
A name another session already holds is refused, and so is an empty one.

Renaming a **pane title** is the separate `rename` command under Windows
below.

### Panes

```
superterm send TARGET TEXT...    type into a pane (appends Enter)
  -n, --no-enter, --sin-intro    do not append Enter
  -k, --key, --tecla NAME        send a named key (repeatable):
                                 Enter/Return/Intro Esc/Escape Tab/BackTab
                                 Space Backspace Up Down Left Right Home End
                                 PgUp PgDn Ins Del F1..F12 C-a..C-z M-x
                                 (the help page lists every Spanish alias)
  --                             remaining words are literal text
  -                              read raw stdin (no Enter appended)
superterm capture TARGET         print the visible screen as UTF-8 text
  -H, --history                  the whole scrollback plus the screen
  -l, --lines N                  only the last N lines
  -o, --output FILE              write to a file instead of stdout
```

### Windows

These work with or without clients attached; attached clients see every
change live.

```
superterm new SESSION[:PANE]     open (split) a new pane
  -c, --class NAME               window class from your configuration
  --cmd COMMAND                  run an ad-hoc command
  --cwd, --dir, --directorio DIR starting directory
  -t, --title NAME               pane title
  -d, --down | -r, --right       split direction (default: down)
superterm close TARGET           close a pane
superterm focus TARGET           set the focused pane ('.' follows it when unique)
superterm rename TARGET NAME     retitle a pane (the session keeps it)
superterm resize TARGET WxH      explicitly resize the shared PTY, e.g. 100x30
superterm minimize TARGET        minimize the window
superterm restore TARGET         undo minimize and zoom
superterm zoom TARGET            maximize and focus the window
superterm organize SESSION [grid|tile|cascade]
```

`rename` sets a **pane title**: the text in that window's title bar, which the
live session keeps until the pane closes and the shell can no longer overwrite.
Omitting `:PANE` selects the focused pane, as every pane command does, so the
report names the session the pane belongs to. To rename the session itself --
a different object, with a different command -- see `rename-session` under
Sessions.

`resize` accepts a normal or minimized window. A maximized/fullscreen pane must
be restored first so its canonical frame and PTY cannot describe different grids.
The CLI refuses to close the last pane on the selected tab. Use `Ctrl-Q k`
in the UI to leave that tab empty, or `Ctrl-Q u` to close the tab if other
tabs remain. **`superterm kill SESSION` ends every tab in the session.**

### Exit codes

- `0`: success.
- `1`: session/pane not found, ambiguous or rejected operation, no sessions,
  or SSH administration/validation failure.
- `2`: invalid command line, option, key name, help topic or argument.
- `3`: connection/protocol failure; `ssh-server status` also uses 3 when the
  dedicated service is down.

Diagnostics go to stderr; command data and help go to stdout.

### Examples

```
superterm send prod:2 tail -f /var/log/syslog
superterm capture prod:2 --history | grep ERROR
cat script.sh | superterm send prod:1 -
superterm new prod --cmd "htop" -t Monitor --right
superterm focus prod:Monitor && superterm send -n . q
superterm organize prod grid
superterm list prod
```

### Multi-user sessions

Up to 8 clients can attach to one session (`superterm attach` from several
terminals). The daemon owns one desktop per tab. Every client shares the
selected tab, window positions, sizes, minimized icons, zoom, fullscreen
and focus. The daemon processes input from all viewers in arrival order.
Each desktop has its own canonical character size.
Attach and physical `SIGWINCH` reports are client metadata only: they never
adapt the desktop or send `TIOCSWINSZ` to a pane. A smaller terminal receives
horizontal and vertical scrollbars for a viewport initially anchored at
canonical `(0,0)`; a larger terminal has unused margin.

Only an explicit IDE action changes the desktop. `Desktop -> Adjust to this
terminal size` adopts that client's usable character area, `Desktop -> Modify
dimensions...` accepts `20x8` through `8192x4094`, and `Desktop -> Show
current dimensions...` reports logical, complete-IDE, terminal and viewport
sizes. Shrinking does not scale windows or resize normal/minimized PTYs. Bounds
stay exact unless no safe draggable title cell would remain visible, in which
case the daemon translates that window by the minimum amount. Maximize and
fullscreen always derive from the canonical desktop, never from the smallest
or newest client. Raw fullscreen passes the geometry gate only when every
attached terminal has the same physical grid and it exactly matches canonical
fullscreen; otherwise viewers use the synchronized renderer and their
scrollable viewport.

Moves, incremental resizes and optional maximize/fullscreen outlines are
relayed while they happen, not only as a final result. During move/resize the
themed status line shows `Window X,Y  WxH` in canonical character coordinates
for the active window—not the desktop. Its size is available from `Desktop ->
Show current dimensions...`.
Per-pane leases allow different viewers to manipulate different panes
concurrently; a maximize hand-off also acquires the previous maximized pane
because both states change atomically. A peer commit cannot rewind the gesture
still held by another viewer. Minimized icons have stable holes: restore frees
one and the next minimize reuses the first free slot without moving the others.
Minimizing the focused pane preserves shared focus until an explicit focus
action selects another pane. Minimize and restore are delivered as one atomic
shared transition.
A stalled client pauses output briefly and is disconnected after a grace
period so it can never block the session. Legacy (pre-3.0) clients still
attach exclusively, exactly as before.

`Ctrl-Q d` disconnects only that viewer. All tabs keep running. The next
attach receives the current tab and can switch to any other tab.

Exiting an interactive client with `Ctrl-Q x` disconnects only that client while
another UI is attached. The last interactive client to exit closes the
session. A live detached session already is the current state; there is no
separate save/no-save exit. The explicit
`superterm kill SESSION` command is always administrative and closes the
whole session regardless of how many clients are attached.

### Dedicated SSH/TCP entry

The commands above control one user's live SuperTerm sessions. The separate
root-only namespace below administers the optional OpenSSH listener:

```sh
sudo superterm ssh-server setup
sudo superterm ssh-server check
sudo superterm ssh-server restart
sudo superterm ssh-server status
sudo superterm ssh-server enable
sudo superterm ssh-server disable
sudo superterm ssh-server uninstall-service
sudo superterm ssh-server authorize USER KEY.pub
sudo superterm ssh-server list-keys [USER]
sudo superterm ssh-server revoke USER SHA256:...
```

After its explicit TCP endpoint is configured, a standard interactive client
uses `ssh -p PORT USER@HOST`. This is a second `sshd` process and service. Its
persistent configuration and host keys live under `/etc/superterm/sshd`; its
PID and service descriptor use their native system paths. It neither edits nor
restarts the host's ordinary SSH service. The authenticated entry is
forced into this same per-user session engine. Network loss and Detach retain
the live session. Remote exec, no-PTY sessions, SCP/SFTP and forwarding are
deliberately rejected. See [SSH_SERVER.md](SSH_SERVER.md) for the complete
authentication, setup and recovery contract.
The built-in summaries are available through `superterm --help ssh` and
`superterm --help ssh-server` without root privileges.

---

## Español

### Destinos

```
SESION             una sesión viva; las órdenes de panel usan el enfocado
SESION:PANEL       forma canónica: índice desde 1 o texto único del título
SESION.PANEL       separador histórico; se prefieren los dos puntos
.                  la única sesión viva (su panel enfocado por defecto)
.:PANEL            un panel de la única sesión
.PANEL o :PANEL    abreviatura histórica de .:PANEL
```

La sesión se resuelve por nombre exacto, forma saneada, nombre único sin
distinguir mayúsculas y, finalmente, prefijo único sin distinguir mayúsculas.
`.` solo es válido cuando existe exactamente una sesión viva. `PANEL` es el
número desde 1 mostrado en el título o una subcadena única del título sin
distinguir mayúsculas ni acentos.

La forma con dos puntos es canónica y no ambigua. Por compatibilidad se acepta
`SESION.PANEL`: si existe una sesión viva con el nombre completo y puntos,
esta gana; en caso contrario, el último punto separa el panel.

`matar` exige siempre el nombre de la sesión. `enviar`, `capturar` y las
órdenes de ventanas exigen siempre destino explícito (`.` cuenta como
explícito).

### ¿A qué pestaña llega una orden?

Las órdenes de panel se aplican a la pestaña seleccionada. La numeración
empieza en 1 dentro de cada pestaña. Por ejemplo, `superterm capturar obra:1`
lee el primer panel de la pestaña activa de la sesión `obra`. Si otro cliente
cambia de pestaña, la misma orden puede llegar a otro programa.

La CLI no ofrece un selector de pestaña. Consulta `superterm listar obra`
antes de enviar texto. Para automatizaciones que necesiten un destino
estable, usa una sesión independiente. Las órdenes `conectar`,
`renombrar-sesion` y `matar` afectan a la sesión completa.

### Sesiones

```
superterm listar [SESION]        tabla de sesiones, o detalle de una
superterm conectar [SESION]      conecta el terminal interactivo
superterm actualizar SESION      actualiza el servidor en vivo en GNU/Linux
superterm matar SESION           termina una sesión y sus programas
superterm renombrar-sesion SESION NOMBRE
                                 renombra una sesión viva
superterm --sesion NOMBRE        nombra la sesión creada al arrancar
superterm --perfil PERFIL [--sesion NOMBRE]
                                 crea otra sesión desde un perfil
```

Por ejemplo, `superterm --perfil flota --sesion revision` abre otra sesión
sin pasar por el selector ni cambiar el perfil predeterminado. Si omites el
nombre, el programa elige uno libre. Rechaza los nombres ocupados y los
perfiles inexistentes o desactivados. Cada ventana SSH inicia una conexión.
Para volver a un SuperTerm remoto concreto, guarda la orden completa, por
ejemplo `ssh -t equipo superterm attach trabajo`, o usa
`postconnect=superterm attach trabajo` en la ventana de una clase SSH.

Instala el ejecutable nuevo mediante sustitución atómica en la misma ruta.
Ejecuta `superterm actualizar trabajo` con el nombre exacto de la sesión.
Puedes hacerlo desde una de sus ventanas. Se conservan el PID del servidor,
las pestañas, las conexiones SSH, el historial y los clientes conectados.
Los clientes cambian de versión al separarlos y volverlos a conectar.

Ambos servidores deben admitir el mismo formato de actualización. Las
versiones publicadas hasta la 5.2.17 carecen de esta función. Mantén abiertas
esas sesiones. El servidor ensaya la restauración en un proceso aparte y
conserva el ejecutable anterior para recuperarse si falla la carga. La copia
temporal en memoria admite hasta 512 MiB. La entrada y la salida se pausan
durante el cambio. Si la sesión está ocupada, termina la operación en curso y
reintenta. Si falta la confirmación, comprueba el estado de la sesión.

Emite la orden con el ejecutable instalado: una copia distinta del árbol de
compilación puede ser rechazada aunque contenga los mismos bytes. Un
administrador puede instalarlo; la cuenta de la sesión ejecuta `actualizar`,
sin `sudo`. La [guía de actualización en caliente](LIVE_UPGRADE.md) detalla
los códigos de salida, la continuidad SSH y las pruebas realizadas.

`listar` imprime NOMBRE, PERFIL, PANELES, CLIENTES y CREADA. PANELES
cuenta las ventanas de la pestaña seleccionada. Al indicar una sesión,
muestra los paneles de esa pestaña con su índice, título, tipo (`local`/`ssh`/`command`),
destino (`usuario@host`), el comando vivo, tamaño del terminal, líneas de
historial y estado (`*` foco, `M` minimizada, `Z` zoom, `!` muerto).

`renombrar-sesion` cambia la identidad del espacio de trabajo, no el título de
un panel. El nombre es aquello a lo que `conectar` se une y lo que nombra la
primera mitad de todo `DESTINO`: tras renombrar `build` a `nightly`, el panel
`build:2` pasa a ser `nightly:2`.

Es seguro con clientes conectados. El nombre lo llevan tres cosas a la vez --el
socket por el que conectan los clientes, el fichero que describe la sesión y el
candado que impide que dos sesiones lo compartan-- y las tres se mueven juntas,
tomando el nombre nuevo antes de soltar el viejo para que nadie pueda quedarse
con ninguno entre medias. A los clientes conectados se les avisa y siguen; nada
se interrumpe y ningún programa se entera.

El nombre se reduce a `[A-Za-z0-9._-]`, cualquier otro carácter pasa a `-`, y
se corta a 64 caracteres; la respuesta dice el nombre que quedó. Un nombre que
ya tenga otra sesión se rechaza, y uno vacío también.

Renombrar el **título de un panel** es la orden aparte `renombrar`, en Ventanas.

### Paneles

```
superterm enviar DESTINO TEXTO...  escribe en un panel (añade Intro)
  -n, --sin-intro, --no-enter      no añadir Intro
  -k, --tecla, --key NOMBRE        envía una tecla con nombre (repetible):
                                   Enter/Return/Intro Esc/Escape Tab/TabAtras
                                   Espacio Retroceso Arriba Abajo Izquierda
                                   Derecha Inicio Fin RePag AvPag Ins Supr
                                   F1..F12 C-a..C-z M-x
  --                               el resto son palabras de texto literal
  -                                lee stdin en crudo (sin Intro)
superterm capturar DESTINO         vuelca la pantalla visible como UTF-8
  -H, --historico                  todo el historial más la pantalla
  -l, --lineas N                   solo las últimas N líneas
  -o, --salida FICHERO             escribe a fichero en vez de stdout
```

### Ventanas

Funcionan con o sin clientes conectados; los conectados ven cada cambio
en vivo.

```
superterm nueva SESION[:PANEL]   abre (divide) un panel nuevo
  -c, --clase NOMBRE             clase de ventana de tu configuración
  --comando ORDEN                ejecuta una orden ad-hoc
  --cwd, --dir, --directorio DIR  directorio inicial
  -t, --titulo NOMBRE            título del panel
  -d, --abajo | -r, --derecha    dirección de la división (por defecto: abajo)
superterm cerrar DESTINO         cierra un panel
superterm foco DESTINO           fija el foco ('.' lo sigue si la sesión es única)
superterm renombrar DESTINO NOMBRE  retitula un panel (la sesión lo conserva)
superterm tamano DESTINO WxH     redimensiona el PTY compartido, ej. 100x30
superterm minimizar DESTINO      minimiza la ventana
superterm restaurar DESTINO      deshace minimizar y zoom
superterm ampliar DESTINO        maximiza la ventana y le da el foco
superterm organizar SESION [rejilla|mosaico|cascada]
```

`tamano` acepta una ventana normal o minimizada. Antes hay que restaurar un
panel maximizado/fullscreen para que su marco canónico y su PTY no describan
rejillas distintas.
La CLI rechaza el cierre del último panel de la pestaña activa. Pulsa
`Ctrl-Q k` en la interfaz para dejar esa pestaña vacía, o `Ctrl-Q u` para
cerrarla si hay otras abiertas. **`superterm matar SESION` cierra todas
las pestañas de la sesión.**

### Códigos de salida

- `0`: éxito.
- `1`: sesión/panel ausente, ambiguo u operación rechazada, sin sesiones, o
  fallo de administración/validación SSH.
- `2`: orden, opción, tecla, tema de ayuda o argumento inválido.
- `3`: fallo de conexión/protocolo; `servidor-ssh estado` también usa 3 cuando
  el servicio dedicado está parado.

Los diagnósticos van a stderr; los datos de órdenes y la ayuda van a stdout.

### Ejemplos

```
superterm enviar prod:2 tail -f /var/log/syslog
superterm capturar prod:2 --historico | grep ERROR
cat script.sh | superterm enviar prod:1 -
superterm nueva prod --comando "htop" -t Monitor --derecha
superterm foco prod:Monitor && superterm enviar -n . q
superterm organizar prod rejilla
superterm listar prod
```

### Sesiones multiusuario

Hasta 8 clientes pueden conectarse a una misma sesión (`superterm
conectar` desde varios terminales). El servidor mantiene un escritorio por
pestaña. Todos los clientes comparten la pestaña seleccionada, el foco, las
posiciones, los tamaños, los iconos minimizados, el zoom y la pantalla
completa. El servidor procesa la entrada de todos por orden de llegada.
Cada escritorio conserva sus propias dimensiones en caracteres. Un attach o un `SIGWINCH`
físico solo actualiza metadatos del cliente: jamás adapta el escritorio ni
envía `TIOCSWINSZ` a un panel. Un terminal pequeño obtiene barras horizontal y
vertical para un área visible inicialmente anclada en `(0,0)`; uno grande deja
margen.

El escritorio solo cambia por una acción explícita del IDE. `Escritorio ->
Ajustar al tamaño de este terminal` adopta el área útil de ese cliente;
`Escritorio -> Seguir el tamaño de este terminal` (opcional, apagado por
defecto, `desktop_follow_terminal`) lo vuelve a pedir cada vez que ese
terminal se queda en un tamaño nuevo, y no hace nada por debajo del mínimo;
`Escritorio -> Modificar dimensiones...` acepta desde `20x8` hasta
`8192x4094`, y `Escritorio -> Mostrar dimensiones actuales...` muestra los
tamaños lógico, IDE completo, terminal y área visible. Al reducir no se escalan
las ventanas ni cambian los PTY normales/minimizados. Sus dimensiones y
posiciones se conservan, salvo que no quede visible ningún punto seguro para
arrastrar el título; entonces el daemon traslada solo lo mínimo. Maximizar y
fullscreen siempre derivan del escritorio canónico, nunca del cliente menor o
del último en conectar. El passthrough crudo supera la condición geométrica
solo cuando todos los terminales conectados tienen el mismo tamaño físico y
este coincide exactamente con el fullscreen canónico; en otro caso conservan
el renderer sincronizado y su área desplazable.

Los movimientos, cambios de tamaño graduales y contornos opcionales de
maximizar/fullscreen se retransmiten mientras ocurren, no solo como resultado
final. Durante mover/redimensionar, la barra de estado muestra `Ventana X,Y  WxH`
en coordenadas canónicas y con el tema activo. Es la geometría de esa ventana,
no la del escritorio; esta última se consulta en `Escritorio -> Mostrar
dimensiones actuales...`. Los leases por panel permiten que
distintos clientes manipulen paneles diferentes a la vez; el relevo de
maximizado también adquiere el panel maximizado anterior porque ambos estados
cambian de forma atómica. El commit de uno no puede hacer retroceder el gesto
que otro aún mantiene. Los iconos minimizados conservan sus huecos: restaurar
libera uno y el siguiente minimizado reutiliza el primero libre sin mover los
demás. Minimizar el panel enfocado conserva el foco compartido hasta una acción
explícita de foco. Minimizar y restaurar son transiciones compartidas y
atómicas. Un cliente atascado pausa la salida brevemente y se
desconecta pasado un periodo de
gracia, de modo que nunca bloquea la sesión. Los clientes antiguos (anteriores
a 3.0) siguen conectando en exclusiva, igual que siempre.

`Ctrl-Q d` desconecta únicamente ese cliente. Los programas de todas las
pestañas siguen en ejecución. Al volver a conectar, verás la pestaña activa.
Para reconstruir la distribución después de reiniciar el equipo, guarda
todas las pestañas con `Ctrl-Q l` y elige el perfil en **Sesiones → Nueva
sesión**.

Salir de un cliente interactivo con `Ctrl-Q x` desconecta solo ese cliente
mientras haya otra interfaz conectada. Cuando sale el último cliente
interactivo, se cierra la sesión. Una sesión viva separada ya es el estado
actual; no hay salidas distintas con/sin guardado. El comando
administrativo explícito `superterm matar SESION` siempre cierra la sesión
completa, independientemente del número de clientes conectados.

### Entrada SSH/TCP dedicada

Las órdenes anteriores controlan las sesiones vivas de un usuario. Este
namespace separado, ejecutado como root salvo la ayuda, administra el listener
OpenSSH opcional:

```sh
sudo superterm servidor-ssh configurar
sudo superterm servidor-ssh comprobar
sudo superterm servidor-ssh reiniciar
sudo superterm servidor-ssh estado
sudo superterm servidor-ssh habilitar
sudo superterm servidor-ssh deshabilitar
sudo superterm servidor-ssh desinstalar-servicio
sudo superterm servidor-ssh autorizar USUARIO CLAVE.pub
sudo superterm servidor-ssh listar-claves [USUARIO]
sudo superterm servidor-ssh revocar USUARIO SHA256:...
```

Tras configurar su endpoint TCP explícito, un cliente interactivo estándar
entra con `ssh -p PUERTO USUARIO@HOST`. Es un segundo proceso `sshd` y servicio.
Su configuración persistente y host keys viven bajo `/etc/superterm/sshd`; el
PID y descriptor del servicio usan las rutas nativas del sistema. No edita ni
reinicia el SSH ordinario del host. La entrada autenticada queda
forzada a este mismo motor de sesiones por usuario. Perder la red o hacer
Detach conserva la sesión viva. Se rechazan deliberadamente exec remoto,
sesiones sin PTY, SCP/SFTP y forwarding. El contrato completo de autenticación,
instalación y recuperación está en [SSH_SERVER.md](SSH_SERVER.md).
Los resúmenes integrados están en `superterm --ayuda ssh` y
`superterm --ayuda servidor-ssh`, sin privilegios root.
