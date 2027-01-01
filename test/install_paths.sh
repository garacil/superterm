#!/bin/bash
# Ensayo local y desechable del instalador, desde la raíz de SuperTerm.
set -eu
raiz=$(mktemp -d)
trap 'rm -rf -- "$raiz"' EXIT
export HOME=$raiz/casa
export SUPERTERM_TEST_HOME_BASE=$raiz/h
mkdir -p "$HOME" "$raiz/copia"
cp -R src vendor test docs tools assets backgrounds packaging examples configure Makefile.in README.md VERSION CHANGELOG.md LICENSE "$raiz/copia/"
cd "$raiz/copia"
./configure --prefix="$HOME/.local" --sysconfdir="$HOME/.config/superterm" > "$raiz/config.log"
# Sólo se instala bajo el prefijo desechable y sólo si se respetó al configurar.
grep -Fx "PREFIX := $HOME/.local" Makefile
grep -Fx "SYSCONFDIR := $HOME/.config/superterm" Makefile
grep -F "BINDIR := $HOME/.local/" Makefile
grep -F "DATADIR := $HOME/.local/" Makefile
grep -F "DOCDIR := $HOME/.local/" Makefile
make install DESTDIR="$raiz/stage" > "$raiz/install.log"
ini=$raiz/stage$HOME/.config/superterm/superterm.ini
test -f "$ini.example"
echo 'PRUEBA-EJEMPLO' > "$ini.example"
make install DESTDIR="$raiz/stage" >> "$raiz/install.log"
grep -Fx 'PRUEBA-EJEMPLO' "$ini.example"
echo '[class.prueba]' > "$ini"
# Evita abrir perfiles o ejecutar comandos de configuración de la máquina.
cat > ruta.pas <<'PAS'
program ruta;
{$mode objfpc}{$H+}
uses st_config;
begin writeln(SystemConfigFile) end.
PAS
mkdir unidades
fpc -dST_CONFIGURED -Mobjfpc -Sh -Fusrc -Fuvendor/fv322 -FUunidades -FE. ruta.pas > "$raiz/pascal.log" || { cat "$raiz/pascal.log"; exit 1; }
echo "Fichero instalado bajo DESTDIR       $ini"
echo "SystemConfigFile sin variable        $(SUPERTERM_INI='' ./ruta)"
echo "SystemConfigFile con variable        $(SUPERTERM_INI="$ini" ./ruta)"
sleep 1
touch Makefile.in
make -s Makefile > "$raiz/regenerar.log"
grep -E '^(PREFIX|SYSCONFDIR) :=' Makefile

grep -Fx "PREFIX := $HOME/.local" Makefile
grep -Fx "SYSCONFDIR := $HOME/.config/superterm" Makefile
test "$(SUPERTERM_INI='' ./ruta)" = "$HOME/.config/superterm/superterm.ini"
test "$(SUPERTERM_INI="$ini" ./ruta)" = "$ini"

# Un paquete puede cambiar SYSCONFDIR al invocar make. Las dos operaciones
# deben emplear esa ruta y conservar el ejemplo de la instalación anterior.
for destino in /paquete/etc /paquete/etc/superterm/; do
    otro="$raiz/stage/paquete/etc/superterm/superterm.ini.example"
    make install DESTDIR="$raiz/stage" SYSCONFDIR="$destino" >> "$raiz/install.log"
    test -f "$otro"
    make uninstall DESTDIR="$raiz/stage" SYSCONFDIR="$destino" >> "$raiz/install.log"
    test ! -e "$otro"
    grep -Fx 'PRUEBA-EJEMPLO' "$ini.example"
done
