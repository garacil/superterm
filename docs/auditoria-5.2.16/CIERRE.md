# Cierre de la auditoría de SuperTerm 5.2.16

Se verificaron los **6 hitos y 41 hallazgos** del [diagnóstico de partida](README.md).
La comparación abarca desde `a5430bf` hasta `b26ca0b`. Ambos ejecutables anuncian
la versión 5.2.16. Para reproducir las mediciones hay que identificar la revisión.

## Transferencia y reconexión por SSH

La ventana de prueba ocupa una terminal de 200 × 50. Las cifras son medianas de
las ejecuciones sin compresión SSH. Los tamaños de muestra se indican en orden
inicial y final.

| Medida | Inicial | Final | Muestras |
|---|---:|---:|---:|
| Salida a la PTY al desplazar una línea | 8.326 B | 378 B | 90 y 45 líneas |
| Tiempo hasta recibir esa línea | 58,47 ms | 55,76 ms | 90 y 45 líneas |
| Tiempo hasta el eco de una tecla | 51,61 ms | 54,74 ms | 42 y 21 teclas |
| Primer contenido tras la marca remota | 201,14 ms | 129,46 ms | 6 y 3 conexiones |
| Reconexión con 31 filas de historial | 188,10 ms | 100,07 ms | 6 y 3 conexiones |
| Reconexión con 3.987 filas de historial | 252,13 ms | 99,25 ms | 6 y 3 conexiones |
| Salida a la PTY durante 80 líneas en 4 s | 675.504 B | 30.330 B | 4 y 2 conexiones |
| Recepción total indicada por OpenSSH durante la prueba de 80 líneas | 740.800 B | 91.730 B | 4 y 2 conexiones |

El descenso del 95,5 % corresponde al volumen de salida a la PTY en ventana.
La recepción total de OpenSSH incluye la apertura y el cierre. La diferencia
entre historiales es pequeña en esta muestra final. La latencia del eco varió
y las mediciones no demuestran una mejora al teclear.

El visor recibe primero la pantalla visible. A continuación el servidor envía
el historial por bloques desde la fila más reciente. Al desplazar la ventana
se reutilizan filas y se corrigen las diferencias restantes. Una comparación
local de diez cuadros con `pyte` dio el mismo contenido de las 100.000 celdas,
atributos, modos y cursor en las dos revisiones.

El [panel de 25.000 líneas](datos/limite-corregido.txt) y los
[seis paneles de 10.000 líneas](datos/varios-corregido.txt) volvieron a mostrar
la aplicación con código de salida 0. Se repitieron ambos casos con el
ejecutable instalado. Se comprobó también la compatibilidad cruzada entre
visores y servidores antiguos y nuevos con 5.000 líneas. El envío diferido
requiere que ambos extremos admitan esa capacidad.

## Cambios y comprobaciones

| Hito | Casos | Revisiones | Comprobación destacada |
|---|---|---|---|
| Reconexión y copia de pantalla | A1–A6, R4 | `d5ae63c`, `b26ca0b` | Orden del historial con salida concurrente, cambio de nombre, dos visores y código 3 al agotar el plazo |
| Datos y perfiles | D1–D8 | `4695721`, `b3ba829` | Destino intacto tras error, ventanas desactivadas, tamaños, clases y una sola apertura con truncado |
| Fluidez por SSH | R1–R3 | `1bac2ae` | Desplazamiento, paso directo de CR y LF y consultas de posición con teclado intercalado |
| CLI | C1–C8 | `4695721` | Orientación, literales, límites numéricos, UTF-8 y fecha de creación |
| Emulación VT y Unicode | T1–T12 | `d5ae63c` | Borrado, inserción, gráficos, selección, cursor y pantalla alternativa |
| Instalación | I1–I3 | `eb5b832` | Regeneración del Makefile, ruta compilada y conservación del ejemplo |

### I4. Ruta de desinstalación al cambiar SYSCONFDIR

La regresión completa detectó un caso adicional después de los 41 hallazgos
iniciales. En `b26ca0b`, `make -n uninstall SYSCONFDIR=/tmp/package-etc`
seguía apuntando al ejemplo de `/etc/superterm`. El Makefile calculaba la
ruta durante la configuración y luego ignoraba el valor dado a `make`.
Ahora calcula el directorio a partir del valor efectivo de `SYSCONFDIR`.
La [prueba de instalación](../../test/install_paths.sh) comprueba ambas
formas de la ruta bajo `DESTDIR` y verifica que el ejemplo anterior siga intacto.

Los [procedimientos de reproducción](PRUEBAS.md) incluyen las dependencias y
los límites de los ensayos. Los archivos finales contienen solo las muestras
en ventana sin compresión. Para contrastarlas con las originales desde la raíz
del proyecto se puede ejecutar lo siguiente.

```bash
a=docs/auditoria-5.2.16
python3 "$a/resumen.py" "$a/datos/vpn.jsonl" "$a/datos/ventana-corregida.jsonl" \
  "$a/datos/flujo.jsonl" "$a/datos/flujo-corregido.jsonl"
```
