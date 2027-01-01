#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ODIN="${ODIN:-/home/antigravity/.local/bin/odin}"

rm -rf "$ROOT/build/win64" "$ROOT/build/win32"
mkdir -p "$ROOT/build/win64" "$ROOT/build/win32"

echo "==> Compiling windows_amd64 COFF objects..."
"$ODIN" build "$ROOT/src/dinput8" -build-mode:obj -target:windows_amd64 -no-entry-point \
    -out:"$ROOT/build/win64/dinput8.obj" -collection:dinput8="$ROOT/src"
x86_64-w64-mingw32-gcc -c "$ROOT/src/win_crt_shim/shim_x64.S" -o "$ROOT/build/win64/shim_x64.obj"

echo "==> Linking build/win64/dinput8.dll..."
lld-link /dll /def:"$ROOT/dinput8.def" /entry:DllMain /out:"$ROOT/build/win64/dinput8.dll" \
    "$ROOT/build/win64"/*.obj \
    /usr/x86_64-w64-mingw32/lib/libkernel32.a \
    /usr/x86_64-w64-mingw32/lib/libuser32.a \
    /usr/x86_64-w64-mingw32/lib/libhid.a \
    /usr/x86_64-w64-mingw32/lib/libbcrypt.a \
    /usr/x86_64-w64-mingw32/lib/libmsvcrt.a \
    /usr/x86_64-w64-mingw32/lib/libmingw32.a \
    /usr/x86_64-w64-mingw32/lib/libmingwex.a \
    /usr/lib/gcc/x86_64-w64-mingw32/13-win32/libgcc.a

cp "$ROOT/build/win64/dinput8.dll" "$ROOT/build/win64/xinput1_3.dll"
cp "$ROOT/build/win64/dinput8.dll" "$ROOT/build/win64/xinput1_4.dll"
cp "$ROOT/build/win64/dinput8.dll" "$ROOT/build/win64/xinput9_1_0.dll"

echo "==> Compiling windows_i386 COFF objects..."
"$ODIN" build "$ROOT/src/dinput8" -build-mode:obj -target:windows_i386 -no-entry-point \
    -out:"$ROOT/build/win32/dinput8.obj" -collection:dinput8="$ROOT/src"
i686-w64-mingw32-gcc -c "$ROOT/src/win_crt_shim/shim_x86.S" -o "$ROOT/build/win32/shim_x86.obj"

echo "==> Linking build/win32/dinput8.dll..."
lld-link /dll /safeseh:no /def:"$ROOT/dinput8.def" /entry:DllMain /out:"$ROOT/build/win32/dinput8.dll" \
    "$ROOT/build/win32"/*.obj \
    /usr/i686-w64-mingw32/lib/libkernel32.a \
    /usr/i686-w64-mingw32/lib/libuser32.a \
    /usr/i686-w64-mingw32/lib/libhid.a \
    /usr/i686-w64-mingw32/lib/libbcrypt.a \
    /usr/i686-w64-mingw32/lib/libmsvcrt.a \
    /usr/i686-w64-mingw32/lib/libmingw32.a \
    /usr/i686-w64-mingw32/lib/libmingwex.a \
    /usr/lib/gcc/i686-w64-mingw32/13-win32/libgcc.a

cp "$ROOT/build/win32/dinput8.dll" "$ROOT/build/win32/xinput1_3.dll"
cp "$ROOT/build/win32/dinput8.dll" "$ROOT/build/win32/xinput1_4.dll"
cp "$ROOT/build/win32/dinput8.dll" "$ROOT/build/win32/xinput9_1_0.dll"

echo "==> Done!"
ls -lh "$ROOT/build/win64/"*.dll "$ROOT/build/win32/"*.dll
