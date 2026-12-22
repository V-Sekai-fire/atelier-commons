#!/usr/bin/env bash
# check_windows_binaries.sh LLVM_MINGW FDB_C_DLL LIBFDB_C_SO WINDOWS_PREFIX
#   - the DLL exports the same functions as the Linux library;
#   - each .exe and .dll is x86-64 PE and imports only DLLs that come with Windows, and fdb_c.dll.
# Each check then runs over a planted fault and must report it.
set -euo pipefail
tools="$1/bin" dll="$2" so="$3" prefix="$4"
scratch="$(mktemp -d)"; trap 'rm -rf "$scratch"' EXIT

"$tools/llvm-readobj" --coff-exports "$dll" | awk '$1 == "Name:" { print $2 }' | sort -u > "$scratch/dll"
"$tools/llvm-nm" -D --defined-only "$so" | awk '{ sub(/@.*/, "", $3); if ($3 ~ /^fdb_/) print $3 }' | sort -u > "$scratch/so"
same_exports() { [ -s "$1" ] && diff "$1" "$2"; }
same_exports "$scratch/dll" "$scratch/so" || { echo "the exports differ (< DLL, > .so)"; exit 1; }
sed 1d "$scratch/dll" > "$scratch/planted"
if same_exports "$scratch/planted" "$scratch/so" > /dev/null; then echo "control: a missing export passed"; exit 1; fi
echo "fdb_c.dll exports the $(wc -l < "$scratch/so") functions of libfdb_c.so"

# The DLLs a Windows install has, named one by one: libc++.dll or libwinpthread-1.dll must not get in.
system='^(advapi32|bcrypt|crypt32|kernel32|mswsock|ntdll|ole32|pdh|psapi|shell32|user32|winmm|ws2_32|dbghelp|iphlpapi|api-ms-win-[a-z0-9-]+|fdb_c)\.dll$'
foreign_imports() { grep -viE "$system" "$1"; }
count=0
for file in "$prefix"/bin/*.exe "$prefix"/bin/*.dll "$prefix"/libexec/*.exe "$dll"; do
	"$tools/llvm-readobj" --file-headers "$file" | grep -q 'Machine: IMAGE_FILE_MACHINE_AMD64' || { echo "$file is not x86-64 PE"; exit 1; }
	"$tools/llvm-readobj" --coff-imports "$file" | awk '$1 == "Name:" && $2 ~ /\.[dD][lL][lL]$/ { print $2 }' | sort -u > "$scratch/imports"
	[ -s "$scratch/imports" ] || { echo "$file: no imports read"; exit 1; }
	if foreign_imports "$scratch/imports"; then echo "$file needs a DLL that Windows does not have"; exit 1; fi
	count=$((count + 1))
done
echo 'libc++.dll' >> "$scratch/imports"
foreign_imports "$scratch/imports" > /dev/null || { echo "control: libc++.dll passed"; exit 1; }
echo "$count programs and libraries need only what Windows has"
