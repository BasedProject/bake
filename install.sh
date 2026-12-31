#!/bin/sh
set -e
cd "$(dirname "$0")" || exit 1

TARGET="${TARGET:-/usr/local}"
CFLAGS="$CFLAGS -std=c99 -O2"
INSTALL="bake"

usage() {
    echo "compiles and installs Bake into /usr/local (or TARGET) in bin/"
    echo ""
    echo "--perl                  Install the perl edition, perl required."
    echo "--target=DIRECTORY      Target directory like /usr or /usr/local"
    echo "--prebuilt              Program is prebuilt"
    echo ""
    exit 1
}

while [ ! -z $1 ]; do
    case $(echo "$1" | cut -d= -f1) in
        "--target")
            TARGET=$(echo "$1" | cut -d= -f2)
            ;;
        "--perl")
            INSTALL="bake.pl"
	    BUILD=1
            ;;
        "--help")
            usage
            ;;
        "--prebuilt")
            BUILD=1
            ;;
        *)
            echo "Unknown option: " $1
            usage
            ;;
    esac
    shift
done

src_build() {
  ./bake.pl -s 1 bake.l $CFLAGS
}

src_install() {
  mkdir -p "$TARGET/bin"
  install -m 755 "$INSTALL" "$TARGET/bin/bake"
}

man_install() {
  mkdir -p "$TARGET/share/man/man1"
  gzip -c bake.1 > "$TARGET/share/man/man1/bake.1.gz"
}

if [ -z $BUILD ]; then
  src_build
fi

if [ -z "$NOMAN" ]; then
  man_install
fi

src_install
