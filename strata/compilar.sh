#!/usr/bin/env bash
# ----------------------------------------------------------------------------
#  strata/compilar.sh — Strata con un icono y un color por tipo de archivo
#
#    compilar.sh            compila la versión instalada (la del paquete) con
#                           los iconos de Yoru y la deja en ~/.local/bin
#    compilar.sh --quitar   vuelve a la del paquete
#
#  Strata no deja cambiar los iconos: van dentro del programa. Aquí se le
#  añaden los de strata/iconos/ y se cambia qué icono lleva cada extensión
#  (iconos.patch). El paquete no se toca: ~/.local/bin va antes en el PATH.
#  Al actualizarse el paquete hay que repetirlo (si no, se sigue usando la
#  compilada, de la versión de antes).
#
#  PENDIENTE (7 dic 2026): aún no se ha llegado a compilar entero. Falta ver
#  que compila, que Strata arranca y que los iconos salen bien en las listas.
#
#  No hace falta sudo: Rust y las librerías se bajan de los repos de Fedora a
#  ~/.cache/yoru-strata, sin instalarlos. Esa carpeta se puede borrar después.
# ----------------------------------------------------------------------------
set -euo pipefail

AQUI="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd -P)"
DESTINO="$HOME/.local/bin/strata"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/yoru-strata"
RAIZ="$CACHE/raiz/usr"
PAQUETES=(cargo rust cairo-devel cairo-gobject-devel fontconfig-devel gdk-pixbuf2-devel glib2-devel
          pango-devel poppler-glib-devel wayland-devel libxkbcommon-devel)

if [[ "${1:-}" == "--quitar" ]]; then
    rm -f "$DESTINO"
    echo "Quitada. Cierra Strata (pkill -x strata) y se abrirá la del paquete."
    exit
fi

version=$(rpm -q --qf '%{VERSION}' strata) || { echo "Strata no está instalado" >&2; exit 1; }
mkdir -p "$CACHE"

echo "==> Rust y librerías"
rm -rf "$CACHE/rpms" "$CACHE/raiz"
mkdir -p "$CACHE/rpms" "$CACHE/raiz"
# (--resolve: solo lo que no está ya instalado)
(cd "$CACHE/rpms" && dnf download -y --resolve --arch x86_64 --arch noarch "${PAQUETES[@]}")
for rpm in "$CACHE"/rpms/*.rpm; do
    (cd "$CACHE/raiz" && rpm2cpio "$rpm" | cpio -idmu --quiet)
done
# Los .so de los -devel apuntan a librerías que ya están en el sistema
find "$RAIZ/lib64" -maxdepth 1 -name '*.so' -xtype l | while read -r enlace; do
    real="/usr/lib64/$(readlink "$enlace")"
    if [[ -e "$real" ]]; then ln -sfn "$real" "$enlace"; fi
done

echo "==> Strata $version"
rm -rf "$CACHE/src"
git -c advice.detachedHead=false clone -q --depth 1 --branch "v$version" https://github.com/lgse/strata "$CACHE/src"
cd "$CACHE/src"
git apply "$AQUI/iconos.patch" || {
    echo "Los cambios de iconos no encajan en la versión $version: hay que rehacer iconos.patch" >&2
    exit 1
}
cp "$AQUI"/iconos/*.svg crates/strata-kit/icons/catppuccin/

echo "==> Compilando (unos minutos)"
PATH_ANTES=$PATH
export PATH="$RAIZ/bin:$PATH" LD_LIBRARY_PATH="$RAIZ/lib64" CARGO_HOME="$CACHE/cargo" RUSTC="$RAIZ/bin/rustc"
export CARGO_NET_RETRY=10 CARGO_NET_GIT_FETCH_WITH_CLI=true
export PKG_CONFIG_PATH="$RAIZ/lib64/pkgconfig:$RAIZ/share/pkgconfig" RUSTFLAGS="-L native=$RAIZ/lib64"
export STRATA_UPDATER=disabled      # (que no se actualice sola y pierda los iconos)
cargo build --locked --profile perf --bin strata
unset LD_LIBRARY_PATH
PATH=$PATH_ANTES

target/perf/strata --version        # (si no arranca, no se instala)
install -Dm755 target/perf/strata "$DESTINO"
echo "==> Lista en $DESTINO. Cierra Strata (pkill -x strata) y vuelve a abrirlo."
