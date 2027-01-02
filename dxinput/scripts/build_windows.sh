#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -z "${ODIN:-}" ]]; then
    if command -v odin >/dev/null 2>&1; then
        ODIN="$(command -v odin)"
    elif [[ -x "$HOME/.local/bin/odin" ]]; then
        ODIN="$HOME/.local/bin/odin"
    else
        echo "ERROR: could not find 'odin' on PATH (set ODIN=/path/to/odin)" >&2
        exit 1
    fi
fi

rm -rf "$ROOT/build/win64" "$ROOT/build/win32"
mkdir -p "$ROOT/build/win64" "$ROOT/build/win32"

find_mingw_lib() {
    local cc="$1" lib="$2" path
    path="$("$cc" -print-file-name="$lib")"
    if [[ ! -f "$path" ]]; then
        echo "ERROR: could not find $lib via $cc (got: $path)" >&2
        exit 1
    fi
    echo "$path"
}

echo "==> Compiling windows_amd64 COFF objects..."
"$ODIN" build "$ROOT/src/dinput8" -build-mode:obj -target:windows_amd64 -no-entry-point \
    -out:"$ROOT/build/win64/dinput8.obj" -collection:dinput8="$ROOT/src"
x86_64-w64-mingw32-gcc -c "$ROOT/src/win_crt_shim/shim_x64.S" -o "$ROOT/build/win64/shim_x64.obj"

echo "==> Linking build/win64/dinput8.dll..."
X64_CC="x86_64-w64-mingw32-gcc"
X64_LIBGCC="$("$X64_CC" -print-libgcc-file-name)"
if [[ ! -f "$X64_LIBGCC" ]]; then
    echo "ERROR: could not find libgcc.a via $X64_CC (got: $X64_LIBGCC)" >&2
    exit 1
fi
lld-link /dll /def:"$ROOT/dinput8.def" /entry:DllMain /out:"$ROOT/build/win64/dinput8.dll" \
    "$ROOT/build/win64"/*.obj \
    "$(find_mingw_lib "$X64_CC" libkernel32.a)" \
    "$(find_mingw_lib "$X64_CC" libuser32.a)" \
    "$(find_mingw_lib "$X64_CC" libadvapi32.a)" \
    "$(find_mingw_lib "$X64_CC" libshell32.a)" \
    "$(find_mingw_lib "$X64_CC" libhid.a)" \
    "$(find_mingw_lib "$X64_CC" libbcrypt.a)" \
    "$(find_mingw_lib "$X64_CC" libntdll.a)" \
    "$(find_mingw_lib "$X64_CC" libmsvcrt.a)" \
    "$(find_mingw_lib "$X64_CC" libmingw32.a)" \
    "$(find_mingw_lib "$X64_CC" libmingwex.a)" \
    "$X64_LIBGCC"

cp "$ROOT/build/win64/dinput8.dll" "$ROOT/build/win64/xinput1_3.dll"
cp "$ROOT/build/win64/dinput8.dll" "$ROOT/build/win64/xinput1_4.dll"
cp "$ROOT/build/win64/dinput8.dll" "$ROOT/build/win64/xinput9_1_0.dll"

echo "==> Compiling windows_i386 COFF objects..."
"$ODIN" build "$ROOT/src/dinput8" -build-mode:obj -target:windows_i386 -no-entry-point \
    -out:"$ROOT/build/win32/dinput8.obj" -collection:dinput8="$ROOT/src"
i686-w64-mingw32-gcc -c "$ROOT/src/win_crt_shim/shim_x86.S" -o "$ROOT/build/win32/shim_x86.obj"

echo "==> Linking build/win32/dinput8.dll..."
X86_CC="i686-w64-mingw32-gcc"
X86_LIBGCC="$("$X86_CC" -print-libgcc-file-name)"
if [[ ! -f "$X86_LIBGCC" ]]; then
    echo "ERROR: could not find libgcc.a via $X86_CC (got: $X86_LIBGCC)" >&2
    exit 1
fi
lld-link /dll /safeseh:no /def:"$ROOT/dinput8.def" /entry:DllMain /out:"$ROOT/build/win32/dinput8.dll" \
    "$ROOT/build/win32"/*.obj \
    "$(find_mingw_lib "$X86_CC" libkernel32.a)" \
    "$(find_mingw_lib "$X86_CC" libuser32.a)" \
    "$(find_mingw_lib "$X86_CC" libadvapi32.a)" \
    "$(find_mingw_lib "$X86_CC" libshell32.a)" \
    "$(find_mingw_lib "$X86_CC" libhid.a)" \
    "$(find_mingw_lib "$X86_CC" libbcrypt.a)" \
    "$(find_mingw_lib "$X86_CC" libntdll.a)" \
    "$(find_mingw_lib "$X86_CC" libmsvcrt.a)" \
    "$(find_mingw_lib "$X86_CC" libmingw32.a)" \
    "$(find_mingw_lib "$X86_CC" libmingwex.a)" \
    "$X86_LIBGCC"

cp "$ROOT/build/win32/dinput8.dll" "$ROOT/build/win32/xinput1_3.dll"
cp "$ROOT/build/win32/dinput8.dll" "$ROOT/build/win32/xinput1_4.dll"
cp "$ROOT/build/win32/dinput8.dll" "$ROOT/build/win32/xinput9_1_0.dll"

echo "==> Done!"
ls -lh "$ROOT/build/win64/"*.dll "$ROOT/build/win32/"*.dll
