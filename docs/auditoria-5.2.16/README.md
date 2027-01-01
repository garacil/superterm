# Auditoría inicial de SuperTerm 5.2.16

[**Ver las correcciones y los resultados finales**](CIERRE.md) · **1 de enero de 2027 · Linux x86-64 · `main` · `a5430bf1857de6e085f2f39f531e68bf28932b6a`**

La mayor diferencia de tráfico aparece cuando una ventana llena se desplaza una línea. En la VPN entre el portátil y el servidor, por cada **131 bytes** que escribió la aplicación, la terminal del portátil recibió **8.326 bytes** en ventana. El modo de pantalla completa con paso directo necesitó **132 bytes**. Hay además un fallo reproducido en ambos equipos que impide volver a ver sesiones vivas con historiales grandes.

[Pruebas, fuentes de Free Pascal y método de reproducción](PRUEBAS.md) · [Mediciones individuales](datos/vpn.jsonl) · [Salida de los casos locales](datos/local.txt)

## Qué corregiría primero

| Prioridad | Efecto comprobado | Primera intervención propuesta |
|---|---|---|
| 1 | Un historial permitido impide `attach` y hasta renombrar la pestaña puede expulsar al visor | Separar pantalla visible e historial y enviar los cambios de nombre por separado. Devolver una causa precisa y código de error |
| 1 | `capture -o` puede destruir un fichero si falla la captura. Se ejecutan órdenes de ventanas deshabilitadas | Publicar ficheros regulares solo al completar la captura y filtrar ventanas antes de construir las pestañas |
| 1 | Dos clientes de la misma sesión ven textos diferentes al salir de una aplicación de pantalla completa | Completar el estado guardado del emulador y comprobar la equivalencia después de cada corte de una secuencia |
| 2 | Una línea desplazada implica unas 64 veces más bytes en ventana en esta carga | Agrupar cambios por coste de emisión y reconocer desplazamientos fiables. Medir bytes, latencia y contenido final |
| 2 | La detección automática encadena tres consultas al terminal | Evaluar la agrupación de las dos consultas de codificación con un tratamiento explícito de respuestas tardías |

Los hallazgos tienen identificador para poder discutirlos por separado. Se distinguen 41 hallazgos, incluidas las observaciones de rendimiento y las limitaciones de compatibilidad. Este documento conserva los síntomas de la revisión inicial. El [informe de cierre](CIERRE.md) recoge las correcciones y las mediciones posteriores.

## 1. Qué cruza la VPN

En el equipo remoto, el demonio mantiene las PTY y el estado de cada panel. El visor que lanza SSH también corre allí. Durante `attach` el demonio le envía una copia binaria por un **socket Unix local**. El visor dibuja el escritorio y OpenSSH transporta esa salida al portátil. La [arquitectura del servicio dedicado](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/docs/SSH_SERVER.md#architecture-two-transports-one-session) y [`st_ssh_entry.pas`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_ssh_entry.pas) también usan el cliente interactivo de SuperTerm. Las cifras de esta auditoría corresponden al SSH ordinario del equipo por la VPN. No se activó ni se midió otro servicio de red.

### R1. Gran amplificación del desplazamiento en ventana

Seis conexiones por modalidad, intercaladas, con 42 ecos y 90 desplazamientos por modalidad. Terminal exterior de 200 × 50, aplicación determinista, sin dibujo de fondo. La latencia es el tiempo hasta recibir el carácter de prueba en la PTY del portátil. Se indican medianas y el percentil 95 observado.

| Modalidad | Bytes por eco | Eco en ms | Bytes por línea | Línea en ms | p95 línea en ms |
|---|---:|---:|---:|---:|---:|
| Aplicación directa por SSH | 1 | 48,63 | 131 | 50,67 | 57,24 |
| SuperTerm en ventana | 46 | 51,61 | 8.326 | 58,48 | 71,20 |
| SuperTerm en pantalla completa con paso directo | 1 | 47,45 | 132 | 46,98 | 60,25 |
| Ventana con compresión de SSH | 46 | 52,39 | 8.326 | 59,98 | 126,01 |

En la [prueba de flujo continuo](datos/flujo.jsonl), la aplicación produjo 80 líneas de 128 dígitos hexadecimales más CR y LF a 20 líneas/s y un marcador final. Cuatro conexiones por modalidad.

| Modalidad | Bytes entregados a la PTY durante la carga | Tiempo hasta el marcador, incluida la producción de 4 s | Recepción que declara SSH en la conexión completa |
|---|---:|---:|---:|
| Directa | 10.401 | 4.050,43 ms | 33.556 B |
| Ventana | 675.504 | 4.059,70 ms | 740.800 B |
| Pantalla completa | 10.481 | 4.051,25 ms | 95.812 B |
| Ventana con compresión | 675.508,5 | 4.056,35 ms | 413.618 B |

En ventana el volumen a la PTY se multiplicó por **64,95** en el flujo continuo. La VPN absorbió el tráfico en esta prueba. El aumento de bytes no equivale a ese mismo aumento de latencia. El contador de OpenSSH abarca también el arranque, las transiciones y el cierre. La diferencia de ese contador entre las dos pruebas en ventana fue del **44,2 %** con compresión. No se midieron paquetes de la VPN. Los datos no demuestran que la compresión mejore la respuesta al teclear.

**Explicación.** [Free Vision](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/vendor/fv322/views.pas#L2221) agrupa redibujados. La unidad `Video` de FPC delega en el controlador registrado. [SuperTerm instala `WideUpdateScreen`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_video.pas#L2445), que [aplaza actualizaciones](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_video.pas#L1793) cuando hay salida pendiente o entrada acumulada. Al emitir [compara cada posición con la misma posición anterior](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_video.pas#L1955). Si todo sube una línea, casi todas las posiciones difieren. Una sola celda coincidente provoca otro posicionamiento antes del siguiente cambio. El emisor también añade el cursor y, cuando hay cuerpo, secuencias de control.

[`salida.py`](salida.py) aisló una actualización de 8.358 bytes. Contenía **371 posicionamientos absolutos que ocupaban 2.918 bytes**. Una mejora medible sería escoger entre reescribir huecos pequeños o mover el cursor por coste en bytes. En una [reproducción local de esos mismos bytes](datos/salida.txt) sustituí 323 movimientos por los dígitos hexadecimales intermedios, solo en la misma fila y con atributos idénticos. Quedaron **6.120 bytes, un 26,8 % menos**. `pyte` terminó con las mismas 10.000 celdas, atributos, modos y posición y visibilidad del cursor. Es una simulación sobre una actualización, sin cambiar el emisor instalado ni medir latencia de esa variante en red.

El siguiente paso sería reutilizar filas desplazadas únicamente cuando se pueda preservar lo que hay fuera del panel, los marcos, solapamientos, caracteres dobles y atributos. Habría que comparar el resultado visible celda a celda y mantener la ruta actual como alternativa.

### R2. La salida de pantalla completa cambia los saltos de línea

La aplicación de prueba pone su PTY interior en modo crudo y escribe `abc LF D CR LF E` desde el origen. El servidor coloca `D` en la cuarta columna. Con `OPOST` y `ONLCR` activos en la PTY exterior, el visor recibe `abc CR LF D CR CR LF E` y coloca `D` en la primera. [`salida.py`](salida.py) cambia únicamente `OPOST` en la PTY desechable y obtiene de nuevo la cuarta columna. Esto explica también el byte adicional observado por línea CR LF.

[`KInit`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_kbd.pas#L1269) ajusta la entrada y conserva `c_oflag`. [`PassthroughFiltered`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_fvui.pas#L5393) reenvía los bytes y [`termios` de Linux](https://man7.org/linux/man-pages/man3/termios.3.html) transforma los LF a la salida. Conviene controlar y restaurar el procesamiento de salida al entrar y salir del paso directo, incluida la salida por error.

### R3. Tres consultas sucesivas al terminal durante la entrada

Mediana general de apertura SSH hasta la marca previa a ejecutar el programa, **580,05 ms** en las 42 conexiones del ensayo principal. A partir de esa marca, la primera entrada en ventana tardó **201,14 ms**. Entre la primera y la tercera petición de posición del cursor transcurrieron **99,24 ms** de mediana en las entradas con tres consultas.

[`CaptureConsoleCursor`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_video.pas#L2465) guarda la posición inicial. [`DetectHostEncoding`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_video.pas#L2098) verifica el origen y mide el avance de £. Cada [lectura de respuesta](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_kbd.pas#L152) tiene un límite propio de 200 ms. Si falla la primera se omiten las siguientes.

En una [comparación independiente](datos/inicio.jsonl) alterné ocho reconexiones normales y ocho con `SUPERTERM_CLIENT_ENCODING=acs` a la misma sesión. Medianas de **189,18 ms** y **86,43 ms**, con tres consultas y una, respectivamente. ACS cambia también la representación de caracteres. Sirve de control experimental y tiene un coste de fidelidad para UTF-8.

### R4. Restaurar más historial tarda más con la misma pantalla

| Reconexión, seis por grupo | Historial de `list` | Bytes de inicio en la PTY | Tiempo desde la marca hasta el contenido |
|---|---:|---:|---:|
| Corta | 31 | 14.886 | 188,10 ms |
| Larga | 3.987 | 14.886 | 252,13 ms |

Se limpió la superficie visible antes de desvincular el visor. La diferencia entre medianas fue de 64,03 ms. La muestra incluye variación de red y carga de los equipos. Por separado, [`pantalla.pas`](pantalla.pas) serializó una rejilla de 196 × 45 con 3.987 filas de 128 caracteres en **12.476.027 bytes**. Esa cifra es del modelo en memoria. No se capturó el socket de la sesión medida.

[`SaveToStream`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L897) escribe registros `TCell` de 24 bytes de uno en uno. [`SendSnapshot`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L5336) copia el flujo a un array y vuelve a formar la trama. [`LoadFromStream`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L1031) lee las celdas individualmente. En una [microprueba de 12 rondas](datos/bloques.csv) sobre 12.264.012 bytes de filas, diez escrituras tardaron 42 ms por celdas y 20,5 ms por filas. Diez lecturas tardaron 38 y 21 ms. Se comprobó igualdad byte a byte. Agrupar operaciones reduce el trabajo en memoria y conserva el tamaño de la trama. La medida excluye asignaciones iniciales, interfaz, protocolo y red.

## 2. Reconexión, pestañas y estado del emulador

### A1. Una sesión válida deja de admitir visores

[`historial.py`](historial.py) crea una PTY interior de 200 × 40, con capacidad de 25.000 líneas de 198 caracteres. Con 3.964 filas de historial vuelve a verse. Con 25.000, la interfaz no llega a aparecer. `list` sigue mostrando el panel. [`limite.py`](limite.py) lo repitió [en el ejecutable instalado del servidor](datos/limite.txt), con 3.962 y 25.000 filas.

[`scrollback` admite hasta 100.000](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/docs/CONFIGURATION.md#L442). Solo las celdas históricas del modelo sintético grande ocupan 25.000 × 198 × 24 = **118.800.000 bytes**. [La copia sintética completa](datos/pruebas-remoto.txt) mide **119.092.315 bytes**. El [límite por trama](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L125) es **117.440.512 bytes**. [`QueueSnapshotFrame`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L5214) la rechaza y [el demonio cierra la conexión](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L5439). El límite depende del contenido y anchura de las filas, no solo del número de líneas.

La corrección de fondo requiere fragmentar el historial o cargarlo bajo demanda con una revisión estable y límites de memoria. El primer dibujo debería poder avanzar con la pantalla visible. Hay que mantener compatibilidad con demonios ya iniciados y ordenar la salida nueva respecto a la copia. Aumentar exclusivamente el límite desplazaría el problema.

### A2. Se comunica un tiempo agotado y se devuelve éxito

El mismo caso registra `session screen snapshot timed out` y `ssh` devuelve **0** sin marcador de la aplicación. [La lectura del cliente](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L2944) usa ese mensaje para cualquier fallo al recibir la pantalla. [El arranque de la interfaz](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_fvui.pas#L3558) agrupa cancelación y error y activa `AbortRun` sin fijar una salida de error. Un script puede registrar como correcta una conexión fallida. [La CLI documenta el código 3 para errores de protocolo](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/docs/CLI.md#L179).

### A3. Cambiar solo el nombre de una pestaña expulsa clientes

Con [`etiqueta.py`](etiqueta.py), `Ctrl-Q e` muestra el nombre nuevo con un historial pequeño. Con 25.000 filas el proceso del visor seguía vivo, conservaba la etiqueta anterior y `list` indicaba **0 clientes**. [`ChangeTab`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L6459) ejecuta `SendSnapshot` para cada visor preparado también en `TAB_RENAME` y reordenaciones. Si falla, llama a `DropClient`. Un cambio de etiqueta debería comunicar los metadatos y la revisión, sin reconstruir todas las pantallas. Los tiempos de este script incluyen las esperas de la prueba.

### A4. Dos clientes dibujan cosas distintas tras salir de la pantalla alternativa

[`visores.py`](visores.py) escribe `abc`, entra en la pantalla alternativa con `CSI ?1049h` y escribe `TEMPORAL`. Se conecta un segundo visor. La aplicación vuelve con `CSI ?1049l` y escribe `X`.

| Qué se consulta | Primera fila |
|---|---|
| Servidor mediante `capture` | `abcX` |
| Visor que presenció la entrada | `abcX` |
| Visor que llegó después | `Xbc` |

[La copia](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L897) incluye las dos rejillas y el indicador de pantalla activa. Omite las coordenadas y atributos de retorno que [consume 1049](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L1925). Es una divergencia visible, aunque ambos reciban el mismo flujo futuro.

### A5. La copia tampoco conserva todos los colores y secuencias en curso

[`pantalla.pas`](pantalla.pas) crea dos emuladores. Uno continúa directamente. El otro carga la copia del primero y recibe exactamente los mismos bytes posteriores. `CSI` representa ESC seguido de `[`. El prefijo termina justo donde se guarda la copia.

| Prefijo y continuación | Original | Tras cargar | Estado que falta en [`SaveToStream`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L897) |
|---|---|---|---|
| `CSI 38;2;12;34;56m A` seguido de `B` | RGB `010C2238` | `00000000` | Color RGB activo |
| Mismo color, `ESC 7` y reset, luego `ESC 8 B` | `010C2238` | `00000000` | Atributos y colores guardados |
| `CSI >4;` seguido de `2mX` | `modifyOtherKeys=2` | `0` | Introductor privado de la secuencia |
| `CSI 38:2::12:` seguido de `34:56mX` | `010C2238` | `01000C22` | Separadores de subparámetros |

Las pruebas de color leen `AttrFgRGB`. El byte alto indica que hay color RGB. Las dos últimas pruebas importan cuando el proceso se reconecta entre dos escrituras parciales. Conviene verificar cada posible punto de corte y comprobar también posiciones, modos y atributos.

### A6. Seis paneles pueden impedir la reconexión incluso con el historial predeterminado

[El ensayo remoto con varios paneles](datos/varios.txt) repitió `attach` en la misma sesión del servidor. Se usaron PTY de 200 × 40, cada una con 10.000 líneas de 198 caracteres. Se dejó `scrollback` sin configurar para utilizar [su valor predeterminado](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_config.pas#L117).

| Paneles en una pestaña | Solo celdas históricas | Resultado |
|---|---:|---|
| 5 | 237.600.000 B | Se ve el marcador de la aplicación |
| 6 | 285.120.000 B | Fallo, mensaje de espera agotada y salida 0 |
| Los 5 iniciales tras retirar el sexto de prueba | 237.600.000 B | Vuelve a verse el marcador |

Cada panel cabe por separado. [`SendSnapshot`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L5336) encola las pantallas sucesivamente durante la misma operación. [`QueueOut`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L4515) limita la escritura inmediata al presupuesto disponible y desconecta al visor si el resto acumulado supera [256 MiB](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L233), es decir, 268.435.456 bytes. Por eso trocear las tramas sin permitir el drenaje de la cola seguiría fallando. El umbral de seis paneles corresponde a esta carga concreta. Con filas más cortas cabe más historial.

## 3. Pérdida de datos, perfiles y opciones

Los casos de CLI y pestañas están en [`casos.py`](casos.py). Para persistencia se añade [`guardar.pas`](guardar.pas). [La salida local](datos/local.txt) conserva las respuestas y los códigos originales.

| ID | Cómo se reproduce y qué ocurre | Causa localizada |
|---|---|---|
| D1 | Una pestaña se deja vacía con `Ctrl-Q k`. Un fichero contiene `PREVIO`. `capture . -o fichero` devuelve 3 y el fichero queda vacío | [`ResolvePane`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_cli.pas#L440) acepta el índice 0 sin paneles. [`fmCreate`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_cli.pas#L865) trunca el destino antes del rechazo del servidor. Validar primero y publicar mediante temporal en el mismo directorio al terminar |
| D2 | Un directorio inexistente dispara `EFCreateError`. `/dev/full` dispara `EWriteError`. Ambas ejecuciones terminan en 217 con traza | [Apertura](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_cli.pas#L865) y [escritura](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_cli.pas#L326) carecen de tratamiento de estas excepciones. El `finally` libera recursos |
| D3 | Un perfil `tabs=1` contiene una ventana `off` con `enabled=0`. Aparece en la barra y su comando crea la marca `ACTIVO` incluso antes de seleccionarla | [La interfaz elige una ventana habilitada](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_fvui.pas#L5200), pero [`RestoreTabs`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L6332) construye las restantes sin comprobar el indicador de ventana |
| D4 | Dos ventanas iguales `V:500;L;L` de 100 × 30 sin límites `bx/by/bw/bh`. En la inicial los paneles miden 45 × 27 y 46 × 27. En la otra ambos miden 98 × 28 y se solapan | [`BuildTab`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L6285) asigna el escritorio completo a cada panel sin dimensiones. El [formato documentado](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/docs/CONFIGURATION.md#L589) sitúa ambos lados en paralelo |
| D5 | Clase `small` con `scrollback=3` y `cmd=seq 1 80`. Al arrancar, `HIST=3`. Con `new . --class small`, `HIST=63`. En una pestaña inicialmente oculta, `HIST=76` | [El arranque](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_fvui.pas#L3675) aplica la clase. [`new`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L6574) usa el valor por defecto y [`BuildTab`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L6314) solo considera la sobreescritura del panel antes de usar ese valor |
| D6 | Guardar y cargar `session.ini` convierte el título `"Ejemplo"` en `Ejemplo`, el argumento `"literal"` en `literal` y recorta espacios exteriores de otro argumento | [`SaveSession`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_session.pas#L135) escribe valores literales. Al cargar desde fichero `TIniFile` recorta espacios y una pareja de comillas. Se necesita una representación reversible |
| D7 | En una copia de perfil, `"Ejemplo"` pasa a `""Ejemplo""` y `'sleep' '5'` a `''sleep' '5''`. Al guardar desde la interfaz, el INI contiene `title="""Ejemplo"""` | [`IniQuoteGuard`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_profiles.pas#L190) añade una capa que el constructor por [flujo de memoria](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_profiles.pas#L530) conserva. Los dos constructores de FPC difieren |
| D8 | Una sola llamada a `SaveSession` con un panel de prueba causa **15 aperturas con truncado** del mismo temporal en `strace` | [`SaveSession`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_session.pas#L117) usa la escritura inmediata predeterminada de `TIniFile` y luego `UpdateFile`. [`WriteSidecar`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L8311) ya emplea `CacheUpdates`. Las 15 operaciones corresponden al temporal, no a 15 reemplazos del archivo final |

### Errores de la interfaz de comandos

| ID | Prueba y resultado | Explicación |
|---|---|---|
| C1 | `new . --right` y `organize . tile` dejan dos paneles apilados de 96 × 11 y 96 × 12. Con `--down` quedan en paralelo de 45 × 27 y 46 × 27 | [La CLI](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_cli.pas#L1042) asigna 0 a abajo y 1 a derecha. [El servidor](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L6548) interpreta 1 como `sdH` y 0 como `sdV`. Hay que organizar para observar el árbol porque la creación centrada es intencional |
| C2 | `send . n` acaba en «nothing to send». `send . key` reclama el nombre de una tecla. `list history` funciona y `capture history` pide destino | [`NormToken`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_cli.pas#L70) y los analizadores de [envío](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_cli.pas#L673) y [captura](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_cli.pas#L800) aceptan palabras sin guion como opciones |
| C3 | `send . -K Enter` y `capture . -L 1` devuelven 0 | También se transforman a minúsculas las opciones cortas, que la [documentación](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/docs/CLI.md#L8) define como exactas |
| C4 | `send . -- -` con entrada estándar vacía devuelve 2 en lugar de escribir un guion | La [regla de entrada estándar](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_cli.pas#L741) se aplica después de juntar el texto, perdiendo la distinción que introdujo `--` |
| C5 | `capture .:4294967297 --lines 1` devuelve datos del panel 1. `capture . --lines 4294967297` solo entrega una línea | [El índice](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_cli.pas#L448) y [la cantidad](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_cli.pas#L812) usan `StrToIntDef`. [`numeros.pas`](numeros.pas) da `TryStrToInt=True` y valor 1 en ambos equipos. Validar con entero más ancho y límites antes de convertir |
| C6 | Con un título de 21 letras `a` y una `ñ`, `list .` acaba el campo en el byte `C3` y un lector UTF-8 estricto falla | [`Copy(...,1,22)`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_cli.pas#L631) parte una cadena de bytes. Es necesario respetar los caracteres completos y el ancho visual |
| C7 | Tras crear otro panel en la misma sesión cambia `CREATED`. En la ejecución guardada pasa de 19:36:46 a 19:36:48 | [`WriteSidecar`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_server.pas#L8326) vuelve a calcular `created` con `Now` en cada actualización |
| C8 | `resize . axb` devuelve 1 y «bad size». Los argumentos inválidos tienen asignado el 2 | [`CmdResize`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_cli.pas#L1226) admite el separador sin validar los dos enteros antes de enviar la petición |

## 4. Emulación de terminal y copia de texto

[`BuildEnv`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_pty.pas#L293) propaga `TERM` y usa `xterm-256color` si falta. En estos equipos `infocmp -1 xterm-256color` anuncia `bce`, `dch`, `ed`, `rep`, `smacs/rmacs` y `smir/rmir`. Las aplicaciones pueden emitir esas secuencias normalmente. Contrasté su significado con [XTerm Control Sequences](https://invisible-island.net/xterm/ctlseqs/ctlseqs.html) y [terminfo de ncurses](https://invisible-island.net/ncurses/man/terminfo.5.html).

Cada fila se reproduce en [`pantalla.pas`](pantalla.pas) con la implementación de `TScreen` del repositorio. Los resultados coinciden en los dos equipos. Para ED0 y ED1 se parte de `ABCDE / FGHIJ / KLMNO` con el cursor en la G. La barra separa filas y los espacios finales no se imprimen.

| ID | Entrada | Resultado y por qué falla |
|---|---|---|
| T1 | `CSI J` y `CSI 1J` | ED0 deja `KL` en la última fila. ED1 deja `DE` en la primera. Esas filas deben vaciarse enteras. [`EraseRange`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L1453) aplica el mismo rectángulo a todas las filas |
| T2 | Historial `old` y visibles `A / B / C`, luego `CSI 3J` | Se borran también las tres filas visibles. En xterm ED3 borra las líneas guardadas. [El caso 3](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L1653) llama además a `BlankRow` |
| T3 | Ancho 5, `ABCDE`, `CSI 4G`, `CSI 4P` | Queda `A` en vez de `ABC`. Al pedir más borrados que columnas disponibles, [el bucle final](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L1723) empieza a la izquierda del cursor |
| T4 | `x`, `CSI 3b`, `!` | Sale `x!` en vez de `xxxx!`. Falta REP en [`DoCSI`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L1557) |
| T5 | `ab`, CR, `CSI 4h`, `X`, `CSI 4l` | Sale `Xb` en vez de `Xab`. Falta el modo de inserción IRM en [`DoCSI`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L1557) |
| T6 | `ESC ( 0`, `lqqk` y `ESC ( B` | Se muestra `lqqk` en vez de `┌──┐`. [`psCharset`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L2272) consume la designación del juego gráfico sin aplicarla |
| T7 | `CSI 48;2;12;34;56m`, `A`, `CSI K` | La A conserva fondo `010C2238` y la celda borrada tiene `00000000`. [El borrado](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L1453) conserva el atributo básico y pierde el RGB exacto |
| T8 | Seleccionar `A漢B` | La extracción lineal da `A漢B` y la selección da `A漢 B`. [`RenderSelection`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L650) interpreta una continuación de longitud cero como espacio |
| T9 | Ancho 4 y `abce` seguido de U+0301 | Queda `abce` y el cursor salta de línea. [`PutRawChar`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L1311) procesa el salto pendiente antes de saber que el acento tiene ancho cero |
| T10 | `A`, `CSI 8m`, `TEST`, `CSI 28m`, `B` | La representación de [la interfaz](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_fvui.pas#L878) enmascara texto. La [captura y selección](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L601) devuelven `ATESTB`. El [contrato escrito en el código](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L44) incluye explícitamente la captura |
| T11 | Escribir `TEMP / B / C` en la pantalla alternativa, reducir de tres filas a dos y volver | `TEMP` aparece en el historial del shell. [`Resize`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L390) guarda filas descartadas también durante 1049. [`ScrollUp`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L1218) ya distingue ambos estados |
| T12 | Ancho 4, `A`, `ESC 7`, `BCD`, `ESC 8`, `X` | Aparece `ABCD / X` en lugar de `AXCD`. [`ESC 8`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_screen.pas#L2024) recupera la posición y arrastra el salto pendiente del borde derecho |

## 5. Configuración de instalación

[`instalacion.sh`](instalacion.sh) repite en un directorio temporal la [instalación de usuario documentada](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/docs/BUILDING.md#L302), usando `DESTDIR` y sin instalar en el sistema.

* **I1. Ruta de configuración.** Con `--sysconfdir="$HOME/.config/superterm"`, [el instalador](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/Makefile.in#L186) añade otro `superterm`. El ejemplo queda en `.config/superterm/superterm/superterm.ini.example`. Al consultar [`SystemConfigFile`](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/src/st_config.pas#L803) en esa compilación, se obtiene `/etc/superterm/superterm.ini`. `SUPERTERM_INI` sí cambia el resultado. Es la ruta de clases y perfiles de sistema. El INI personal tiene otra función.
* **I2. Pérdida de opciones al regenerar.** Tras actualizar la fecha de `Makefile.in` y ejecutar `make Makefile` en la copia, `PREFIX` y `SYSCONFDIR` vuelven a `/usr/local` y `/etc`. [La regla](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/Makefile.in#L178) ejecuta `./configure` sin los argumentos iniciales.
* **I3. Ejemplo sobrescrito.** Si solo existe un `superterm.ini.example` modificado, una segunda instalación elimina la marca del ensayo. [El condicional](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/Makefile.in#L198) comprueba `superterm.ini`. [La guía](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/docs/BUILDING.md#L288) indica que se conservaría el ejemplo existente. La prueba no mostró pérdida del INI activo.

## Recomendaciones para la revisión inicial y límites de la prueba

* Si `attach` falla, se puede comprobar la sesión con `superterm list NOMBRE` y leer el texto con `superterm capture NOMBRE:1 --history`. En el caso A1, el visor no llegó a abrirse pero se pudieron extraer 4.974.864 bytes de texto que incluían 24.998 filas completas de prueba y el marcador. Esas filas solas exceden el límite de A1. En A6 se recuperaron las 10.000 filas completas y el marcador del primer panel. La captura no reconstruye el estado interactivo ni los estilos. D1 aconseja evitar destinos existentes con `-o`.

* Para una aplicación que produce muchas líneas, `Ctrl-Q f` permitió el paso directo en esta prueba. [Todas las terminales conectadas deben coincidir con la geometría canónica](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/docs/CLI.md#L221). Si hay visores de otros tamaños, se utiliza el dibujado sincronizado. Conviene tener presente R2.
* Para comparar el volumen de la conexión en ventana se puede usar `ssh -C -t ALIAS_SSH 'superterm attach NOMBRE'` en un perfil que ya exista. El beneficio depende de la carga. No se cambió la configuración SSH.
* Para nuevas sesiones con líneas largas, limitar el historial reduce el riesgo de A1. D5 impide confiar únicamente en `scrollback` para paneles creados posteriormente. Reducir el valor en el fichero de configuración no recupera por sí solo un panel ya cargado.
* Esta revisión cubre las rutas descritas. No equivale a verificar todas las combinaciones de opciones, sistemas operativos o emuladores. Se distinguió `attach` de una sesión viva de la reconstrucción de un perfil guardado, que vuelve a iniciar procesos y [no conserva el texto del historial](https://github.com/garacil/superterm/blob/a5430bf1857de6e085f2f39f531e68bf28932b6a/docs/TABS.md#L64).
