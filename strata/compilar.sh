#!/usr/bin/env bash
# ----------------------------------------------------------------------------
#  strata/compilar.sh — Strata con un icono y un color por tipo de archivo
#
#    compilar.sh            compila Strata (la versión de VERSION, abajo) con
#                           los iconos de Yoru y la deja en ~/.local/bin
#    compilar.sh --quitar   vuelve a la del paquete
#
#  Strata no deja cambiar los iconos: van dentro del programa. Aquí se le
#  añaden los de strata/iconos/ y se cambia qué icono lleva cada extensión
#  (iconos.patch). El paquete no se toca: ~/.local/bin va antes en el PATH.
#  La versión es la de iconos.patch, no la del paquete: el código cambia mucho
#  de una a otra. Para pasar a una nueva: cambiar VERSION, rehacer el parche si
#  no encaja y repetirlo (mientras, se sigue usando la compilada).
#
#  Tarda: unos 20 minutos en un i5-8350U. install.sh no lo lanza por eso.
#
#  No hace falta sudo: Rust y las librerías se bajan de los repos de Fedora a
#  ~/.cache/yoru-strata, sin instalarlos. Esa carpeta se puede borrar después.
# ----------------------------------------------------------------------------
set -euo pipefail

AQUI="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd -P)"
VERSION=1.3.0       # (la de iconos.patch)
DESTINO="$HOME/.local/bin/strata"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/yoru-strata"
RAIZ="$CACHE/raiz/usr"
PAQUETES=(cairo-devel cairo-gobject-devel fontconfig-devel gdk-pixbuf2-devel glib2-devel
          pango-devel poppler-glib-devel wayland-devel libxkbcommon-devel)

if [[ "${1:-}" == "--quitar" ]]; then
    rm -f "$DESTINO"
    echo "Quitada. Cierra Strata (pkill -x strata) y se abrirá la del paquete."
    exit
fi

mkdir -p "$CACHE"

# El Rust del sistema si está; si no, se baja. Mezclarlos no vale: --resolve se
# salta lo ya instalado y el rustc bajado se quedaría sin su librería estándar
rust_bajado=0
if ! rpm -q cargo rust >/dev/null 2>&1; then
    rust_bajado=1
    PAQUETES+=(cargo rust rust-std-static)
fi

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

echo "==> Strata $VERSION"
rm -rf "$CACHE/src"
git -c advice.detachedHead=false clone -q --depth 1 --branch "v$VERSION" https://github.com/lgse/strata "$CACHE/src"
cd "$CACHE/src"
git apply "$AQUI/iconos.patch" || {
    echo "Los cambios de iconos no encajan en la versión $VERSION: hay que rehacer iconos.patch" >&2
    exit 1
}
cp "$AQUI"/iconos/*.svg crates/strata-kit/icons/catppuccin/

echo "==> Compilando (unos 20 minutos)"
PATH_ANTES=$PATH
# (target, fuera de src: así al repetirlo solo se compila lo de Strata)
export CARGO_HOME="$CACHE/cargo" CARGO_TARGET_DIR="$CACHE/target"
if (( rust_bajado )); then
    export PATH="$RAIZ/bin:$PATH" LD_LIBRARY_PATH="$RAIZ/lib64" RUSTC="$RAIZ/bin/rustc"
else
    export PATH="/usr/bin:$PATH" RUSTC=/usr/bin/rustc
fi
export CARGO_NET_RETRY=10 CARGO_NET_GIT_FETCH_WITH_CLI=true
export PKG_CONFIG_PATH="$RAIZ/lib64/pkgconfig:$RAIZ/share/pkgconfig" RUSTFLAGS="-L native=$RAIZ/lib64"
export STRATA_UPDATER=disabled      # (que no se actualice sola y pierda los iconos)
cargo build --locked --profile perf --bin strata
unset LD_LIBRARY_PATH
PATH=$PATH_ANTES

"$CACHE/target/perf/strata" --version        # (si no arranca, no se instala)
install -Dm755 "$CACHE/target/perf/strata" "$DESTINO"
echo "==> Lista en $DESTINO. Cierra Strata (pkill -x strata) y vuelve a abrirlo."
