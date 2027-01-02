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

link_dll() {
    local out_dir="$1"
    local dll_name="$2"
    local def_file="$3"
    local cc="$4"
    local libgcc="$5"
    shift 5
    local extra_flags=("$@")

    echo "==> Linking $out_dir/$dll_name using $(basename "$def_file")..."
    lld-link /dll "${extra_flags[@]}" /def:"$def_file" /entry:DllMain /out:"$out_dir/$dll_name" \
        "$out_dir"/*.obj \
        "$(find_mingw_lib "$cc" libkernel32.a)" \
        "$(find_mingw_lib "$cc" libuser32.a)" \
        "$(find_mingw_lib "$cc" libadvapi32.a)" \
        "$(find_mingw_lib "$cc" libshell32.a)" \
        "$(find_mingw_lib "$cc" libhid.a)" \
        "$(find_mingw_lib "$cc" libbcrypt.a)" \
        "$(find_mingw_lib "$cc" libntdll.a)" \
        "$(find_mingw_lib "$cc" libmsvcrt.a)" \
        "$(find_mingw_lib "$cc" libmingw32.a)" \
        "$(find_mingw_lib "$cc" libmingwex.a)" \
        "$libgcc"
}

echo "==> Compiling windows_amd64 COFF objects..."
"$ODIN" build "$ROOT/src/dinput8" -build-mode:obj -target:windows_amd64 -no-entry-point \
    -out:"$ROOT/build/win64/dinput8.obj" -collection:dinput8="$ROOT/src"
x86_64-w64-mingw32-gcc -c "$ROOT/src/win_crt_shim/shim_x64.S" -o "$ROOT/build/win64/shim_x64.obj"

X64_CC="x86_64-w64-mingw32-gcc"
X64_LIBGCC="$("$X64_CC" -print-libgcc-file-name)"
if [[ ! -f "$X64_LIBGCC" ]]; then
    echo "ERROR: could not find libgcc.a via $X64_CC (got: $X64_LIBGCC)" >&2
    exit 1
fi
link_dll "$ROOT/build/win64" "dinput8.dll"      "$ROOT/dinput8.def"      "$X64_CC" "$X64_LIBGCC"
link_dll "$ROOT/build/win64" "xinput1_3.dll"    "$ROOT/xinput1_3.def"    "$X64_CC" "$X64_LIBGCC"
link_dll "$ROOT/build/win64" "xinput1_4.dll"    "$ROOT/xinput1_4.def"    "$X64_CC" "$X64_LIBGCC"
link_dll "$ROOT/build/win64" "xinput9_1_0.dll"  "$ROOT/xinput9_1_0.def"  "$X64_CC" "$X64_LIBGCC"

echo "==> Compiling windows_i386 COFF objects..."
"$ODIN" build "$ROOT/src/dinput8" -build-mode:obj -target:windows_i386 -no-entry-point \
    -out:"$ROOT/build/win32/dinput8.obj" -collection:dinput8="$ROOT/src"
i686-w64-mingw32-gcc -c "$ROOT/src/win_crt_shim/shim_x86.S" -o "$ROOT/build/win32/shim_x86.obj"

X86_CC="i686-w64-mingw32-gcc"
X86_LIBGCC="$("$X86_CC" -print-libgcc-file-name)"
if [[ ! -f "$X86_LIBGCC" ]]; then
    echo "ERROR: could not find libgcc.a via $X86_CC (got: $X86_LIBGCC)" >&2
    exit 1
fi
link_dll "$ROOT/build/win32" "dinput8.dll"      "$ROOT/dinput8.def"      "$X86_CC" "$X86_LIBGCC" /safeseh:no
link_dll "$ROOT/build/win32" "xinput1_3.dll"    "$ROOT/xinput1_3.def"    "$X86_CC" "$X86_LIBGCC" /safeseh:no
link_dll "$ROOT/build/win32" "xinput1_4.dll"    "$ROOT/xinput1_4.def"    "$X86_CC" "$X86_LIBGCC" /safeseh:no
link_dll "$ROOT/build/win32" "xinput9_1_0.dll"  "$ROOT/xinput9_1_0.def"  "$X86_CC" "$X86_LIBGCC" /safeseh:no

echo "==> Done!"
ls -lh "$ROOT/build/win64/"*.dll "$ROOT/build/win32/"*.dll
