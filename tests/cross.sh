#!/bin/bash
# Build tests/*.c, *.cc with the cross toolchain (build/$objtype/cross) and run
# them in the 9front guest (the tree's sys/src/build/host/guest/boot-cli.sh, PLAN9,
# default TREE of paths.env; the programs in /tests): APE and native Plan 9 C, C++ (exceptions), gcc's
# APE (C99 math, stdio, time, wide characters, pthreads) and libstdc++
# over it. Prints one line per
# program: "name ok" or "name FAIL ...". Needs the 9front tree built.
set -e
TOP=$(cd "$(dirname "$0")/.." && pwd)
. "$TOP/scripts/9space-paths.sh"	# TREE, TREE_GCC, GCC_DIR, ... (the distribution's paths.env)
export objtype=${objtype:-amd64}
# riscv64: the branch with the port, beside the tree
[ -n "$PLAN9" ] || [ $objtype != riscv64 ] || [ ! -d "$TREE_RISCV" ] || PLAN9=$TREE_RISCV
export PLAN9=$(cd "${PLAN9:-$TREE}" && pwd)
case $objtype in amd64) TARGET=x86_64-pc-plan9 ;; 386) TARGET=i686-pc-plan9 ;; riscv64) TARGET=riscv64-unknown-plan9 ;; arm64) TARGET=aarch64-pc-plan9 ;; esac
X=${BUILD:-$TOP/build}/$objtype/cross/bin/$TARGET
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/extra/tests"
O=$T/extra/tests
$X-gcc -O2 -o "$O/ape" "$TOP/tests/ape.c"
$X-gcc -O2 -nostdinc -I"$PLAN9/$objtype/include" -I"$PLAN9/sys/include" -fplan9-extensions \
	-fno-builtin -c -o "$T/plan9.o" "$TOP/tests/plan9.c"
$X-gcc -nostdlib -o "$O/plan9" "$T/plan9.o" -L"$PLAN9/$objtype/lib.gcc" -lc -lgcc
$X-g++ -O2 -o "$O/cxx" "$TOP/tests/cxx.cc"
$X-g++ -O2 -o "$O/eh" "$TOP/tests/eh.cc"
# c99math: fenv needs -frounding-math (gcc's FENV_ACCESS)
$X-gcc -O2 -frounding-math -o "$O/c99math" "$TOP/tests/c99math.c"
for p in default c99stdio c99time c99wchar pthread stdiothreads; do
	$X-gcc -O2 -o "$O/$p" "$TOP/tests/$p.c"
done
$X-g++ -O2 -o "$O/cxxlib" "$TOP/tests/cxxlib.cc"
$X-g++ -O2 -o "$O/cxxthreads" "$TOP/tests/cxxthreads.cc"
tests="ape plan9 default cxx eh c99math c99stdio c99time c99wchar pthread stdiothreads cxxlib cxxthreads"
cmds=()
for p in $tests; do
	cmds+=("/tests/$p; if(~ \$status '') echo $p ok; if not echo $p FAIL \$status")
done
re="^(${tests// /|}) "
cd "$PLAN9"
UFS_EXTRA=$T/extra bash "$PLAN9/sys/src/build/host/guest/boot-cli.sh" "${cmds[@]}" > "$T/log" 2>&1 || true
tr -d '\r' < "$T/log" > "${BUILD:-$TOP/build}/$objtype/cross-test.log"
# the failures the programs print, then the results
grep -E "^(${tests// /|}): FAIL" "${BUILD:-$TOP/build}/$objtype/cross-test.log" || true
grep -E "$re(ok|FAIL)" "${BUILD:-$TOP/build}/$objtype/cross-test.log" || { tail -20 "${BUILD:-$TOP/build}/$objtype/cross-test.log"; exit 1; }
[ "$(grep -cE "${re}ok" "${BUILD:-$TOP/build}/$objtype/cross-test.log")" = "$(echo $tests | wc -w)" ]
