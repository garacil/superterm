# Cómo repetir la auditoría

[Volver al informe](README.md)

## Entorno y alcance de la intervención

Pruebas del 1 de enero de 2027 sobre `a5430bf1857de6e085f2f39f531e68bf28932b6a` en Linux x86-64. El portátil y el servidor estaban conectados por una VPN. Se utilizó el alias SSH configurado en la cuenta habitual, con comprobación de la clave del servidor.

En el servidor comprobé rama, árbol y relación entre revisiones. `git pull --ff-only` avanzó `main` desde `a5823a5`. Compilé con `./configure` y `make release`, preparé `make install` en `DESTDIR` y sustituí el ejecutable mediante renombrado en el directorio de instalación. Se comprobaron los recursos instalados y se mantuvieron las sesiones en curso. El proceso de un demonio previo conserva su binario hasta que termine. Las mediciones usan sesiones nuevas y temporales.

```text
/usr/local/bin/superterm -V
superterm 5.2.16

SHA-256 de bin/superterm y /usr/local/bin/superterm en el servidor
a941854086e8f2a0f12d99e890e0c2f715a541907a6633c569c4e0eabd5ac6ee
```

El proyecto, las herramientas locales y los manuales tenían versiones distintas. Contrasté `fpc -iV` con `compiler/version.pas`. En el portátil ambos dan **3.2.4**. El compilador remoto es **3.2.2**, pero su árbol `/usr/lib/fpc/src` indica **3.3.1**. Los manuales oficiales instalados en el portátil son de **3.2.2**, edición de mayo de 2021. Las referencias a implementaciones de RTL y FCL que siguen se refieren a las fuentes locales de 3.2.4. Las [pruebas ejecutadas en el remoto](datos/pruebas-remoto.txt) verifican el comportamiento con su compilador real.

## Referencias Pascal utilizadas

Se consultaron copias locales de los manuales oficiales en PDF, HTML y texto. Las numeraciones corresponden a `txt/rtl.txt`, `txt/fcl.txt` y `txt/ref.txt`. Las rutas de esta tabla son relativas a `/usr/lib/fpc/src/`, salvo `vendor/`, que pertenece al proyecto.

| Unidad y referencia oficial | Fuente revisada | Comportamiento relevante |
|---|---|---|
| `Classes`, RTL 4.52.4, 4.61.8 y 4.71.8 | `rtl/objpas/classes/streams.inc`, líneas 181–209, 515–585, 681–714 y 767–783 | `fmCreate` crea o trunca. `WriteBuffer` propaga un error de escritura si no completa la petición. `TMemoryStream` comprueba capacidad y copia los datos en cada escritura. Su capacidad crece por bloques |
| `IniFiles`, FCL 23.6, en especial 23.6.7, 23.6.14 y 23.6.16 | `packages/fcl-base/src/inifiles.pp`, 961–1008, 1066–1143, 1168–1191, 1343–1397 | Se recortan espacios. El constructor por nombre de fichero activa `ifoStripQuotes` en el uso estudiado. El de flujo no lo añade. Con `CacheUpdates=False` se reescribe el contenido en cada cambio |
| `System` y `SysUtils`, RTL 75.11.71 y 76.15.244 | `rtl/inc/astrings.inc`, 891 y 1058, `rtl/inc/sstrings.inc`, 1144 y siguientes, `rtl/objpas/sysutils/sysstr.inc`, 1001 y 1083 | `Copy` de `AnsiString` usa posiciones de byte. `StrToIntDef` delega en `TryStrToInt` y este en `Val`. La prueba aislada muestra la reducción a 32 bits en los ejecutables examinados |
| Matrices dinámicas, manual de referencia, apartado «Dynamic arrays» | `rtl/inc/dynarr.inc`, 140 y 215–257 | `SetLength` independiza una matriz compartida al redimensionar. Reutilizar la variable local `Row` en la lectura del historial no implica que todas las filas finales compartan contenido |
| `BaseUnix`, `Sockets` y `SysUtils`, RTL 1.4.53, 72.4.12, 72.4.14 y 76.15.154 | `rtl/linux/bunxsysc.inc`, 497, `packages/rtl-extra/src/linux/unixsock.inc`, 154–171, `rtl/unix/sysutils.pp`, 310 | `fpPoll` trabaja con milisegundos. `fpSend` y `fpRecv` devuelven cantidades efectivas. [Los bucles de SuperTerm](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L1116) avanzan por los bytes transferidos. `GetTickCount64` intenta usar un reloj monótono |
| `Video`, RTL 86.6.13 y 86.6.18, y Free Vision | `packages/rtl-console/src/inc/video.inc`, 181 y 217, [`vendor/fv322/views.pas`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/vendor/fv322/views.pas#L890), 890–897, 1457, 2221 y 4421 | El bloqueo de actualización agrupa operaciones de vistas. `Video.UpdateScreen` delega en el controlador. Se revisó la [versión modificada de Free Vision incluida en el proyecto](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/vendor/fv322/README.md) |
| `Keyboard` y `Termio` | `packages/rtl-console/src/unix/keyboard.pp`, 122–142, `rtl/linux/termiosproc.inc`, 48, [`src/st_kbd.pas`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_kbd.pas#L1269) | El teclado Unix estándar llama a `CFMakeRaw`, que desactiva `OPOST`. SuperTerm instala un controlador distinto. La prueba manipula solo la PTY de ensayo |

Se revisaron las rutas del visor, emulación, teclado, PTY, CLI, configuración, perfiles, persistencia, protocolo, instalación y sus pruebas pertinentes. Se usaron también el [catálogo de referencias](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/docs/references/index.md), [los contratos de prueba](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/test/README.md) y [las mediciones previas del proyecto](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/docs/baselines/README.md). La revisión de FPC se concentró en las unidades y funciones relevantes para esos casos.

## Ejecución local

Desde la raíz de una copia de la revisión indicada, con las dependencias de prueba del proyecto y una cuenta normal. La carpeta de auditoría debe estar bajo `docs/`. Para reproducir el estado inicial, copia esta carpeta a una copia independiente de `a5430bf`. Para comprobar las correcciones usa una copia de la rama actual.

```bash
./configure
make release
a=docs/auditoria-5.2.16
bash "$a/local.sh" grande
```

El script compila los programas Pascal en un temporal y usa `test/stlib.py` contra `bin/superterm`. Las pruebas utilizan `HOME` separados y cierran los demonios creados. Se necesita Python con `pyte`. Con `strace` se cuenta también el truncado del temporal de sesión. `/dev/full` es un dispositivo de prueba de Linux. Los casos grandes consumen varios cientos de MiB y conviene ejecutarlos de uno en uno. Omitir `grande` excluye solo la medición sintética mayor de `pantalla.pas`. Para evitar todos los casos grandes se pueden ejecutar individualmente los demás ficheros.

| Fichero | Observación |
|---|---|
| [`numeros.pas`](numeros.pas) | Conversión de entradas numéricas fuera del intervalo de `LongInt` |
| [`guardar.pas`](guardar.pas) | Sesión guardada en disco y copia de perfil en memoria |
| [`pantalla.pas`](pantalla.pas) | Secuencias VT, copias, tamaños reales y continuidad del analizador |
| [`bloques.pas`](bloques.pas) | Compara 3.987 filas de 128 registros en memoria, alterna el orden y valida igualdad |
| [`casos.py`](casos.py) | CLI, perfiles, tamaños, clases y fichero de destino |
| [`visores.py`](visores.py) | Dos clientes, una misma PTY y retorno de la pantalla alternativa |
| [`salida.py`](salida.py) | Cuenta posiciones de cursor y contrasta salida con y sin procesamiento de la PTY |
| [`historial.py`](historial.py) y [`etiqueta.py`](etiqueta.py) | Reconexión, códigos de salida, etiqueta y número de clientes |
| [`instalacion.sh`](instalacion.sh) | Reconstrucción e instalación de prueba en una copia desechable bajo `DESTDIR` |

[`datos/local.txt`](datos/local.txt) conserva una ejecución de conjunto con el nombre de usuario y equipo del prompt sustituidos. Los `RESULT: PASS` de estos observadores indican que el arnés terminó y limpió sus procesos. Los síntomas se leen en la salida anterior a cada marca. [`datos/bloques.csv`](datos/bloques.csv) corresponde a la ronda de referencia para R4, anterior a la repetición conjunta.

## Ejecución sobre la VPN

[`fluidez.py`](fluidez.py) y [`limite.py`](limite.py) usan OpenSSH y Python 3. Sustituye `ALIAS_SSH` por el alias de un servidor de pruebas. Se requiere acceso ya operativo al alias y `superterm` en el PATH remoto. Crean un `HOME` remoto desechable por prueba, con un INI propio y un único programa sintético. Se verifica la clave del equipo y se desactiva la reutilización de conexiones. Las órdenes siguientes producen nuevas medidas en un directorio diferente del que guarda las observaciones originales.

```bash
a=docs/auditoria-5.2.16
d=$(mktemp -d)
python3 "$a/fluidez.py" ALIAS_SSH 6 > "$d/vpn.jsonl"
python3 "$a/fluidez.py" ALIAS_SSH 4 --flujo > "$d/flujo.jsonl"
python3 "$a/fluidez.py" ALIAS_SSH 8 --inicio > "$d/inicio.jsonl"
python3 "$a/resumen.py" "$d"/*.jsonl
python3 "$a/limite.py" ALIAS_SSH
python3 "$a/limite.py" ALIAS_SSH --varios
```

El ensayo de varios paneles usa seis procesos sintéticos y varios cientos de MiB en el remoto. Retira solo el sexto panel de su sesión temporal para confirmar que los cinco originales vuelven a ser accesibles.

Para recalcular las cifras ya recogidas basta ejecutar `python3 docs/auditoria-5.2.16/resumen.py docs/auditoria-5.2.16/datos/*.jsonl`.

* `ssh_ms` mide desde antes de arrancar `ssh` hasta recibir `BEGIN_MEASURE`. Incluye la conexión, autenticación e inicio del comando remoto. `ready_ms` empieza en esa marca y termina al leer `READY_TEST`. `init_bytes` incluye el breve drenaje posterior al marcador.
* La PTY exterior tiene 200 × 50 y `TERM=xterm-256color`. El programa de medida contesta las peticiones de posición como una terminal UTF-8. Cada respuesta viaja por SSH. `cpr_ms` registra la recepción de cada petición relativa a la marca inicial. La prueba de límite usa `stty` y comprueba la presencia del marcador sin simular estas respuestas.
* `echo` y `scroll` contienen pares de milisegundos y bytes entregados a la PTY local. El programa usa un generador determinista y un delimitador por acción. La espera de drenaje se incluye en el recuento de bytes y queda fuera de la latencia. La latencia termina al leer el marcador y no incluye el repintado físico del emulador gráfico.
* En `full` se pulsa `Ctrl-Q f` tras dibujar la ventana y se revierte al terminar. En `direct` se ejecuta la misma aplicación sin SuperTerm. Los recuentos de `ssh_received` proceden del resumen de `ssh -v` de la conexión entera. La comparación de compresión se hace entre las dos modalidades de ventana, con las mismas acciones.
* En `vpn.jsonl` cada ronda contiene cuatro inicios y tres reconexiones de la prueba de ventana sin compresión. `short` usa el historial inicial. `fill` añade 4.000 líneas. `long` vuelve a conectar después de limpiar lo visible. Las mediciones `hist` se toman con `list` tras las fases que producen las líneas.
* En `flujo.jsonl` cada modalidad recibe 80 líneas espaciadas 50 ms tras el calentamiento. En `inicio.jsonl` se alterna la codificación automática con la de compatibilidad sobre una misma sesión. El resumen calcula medianas y usa el elemento de rango superior para el percentil 95.
* Las mediciones de red son observaciones de esta VPN. Las repeticiones son pequeñas, especialmente para los percentiles, y hubo pruebas locales ejecutándose a la vez. Estas pruebas de diagnóstico son independientes del protocolo de aceptación de cambios de rendimiento de `docs/baselines`, que pide muestras adicionales y dos compilaciones comparables. No se midieron pérdida de paquetes, ancho de banda disponible, pintura de una GUI real ni rendimiento de otras VPN.

## Resultado de la batería inicial en `a5430bf`

En una copia temporal de la revisión auditada, con `HOME` aislado y como usuario normal, compilé las variantes de publicación, depuración y pruebas. [Registro resumido por prueba](datos/regresion.txt).

* En la primera ejecución de `make test` pasaron 118 de 119 pruebas. `background_assets_test.py` falló al abrir `screenshots/desktop-goody.png`, que yo había omitido al preparar la copia temporal.
* Tras restaurar los archivos de referencia de esa misma revisión ejecuté `python3 test/run_tests.py --project-dir "$PWD" background_assets_test.py`. Pasó. Quedan **119 de 119 pruebas con resultado satisfactorio** contando esa repetición.
* El propio arnés omitió `LIVE_STRESS` prolongado y la integración del servidor real de OpenSSH que requiere UID efectivo 0. Sí se ejecutaron conexiones reales al SSH habitual del servidor. No se modificaron servicios.
* Los casos adicionales de esta auditoría reproducen comportamientos que la batería anterior no detectó. Se ofrecen como observadores independientes de `make test`.
