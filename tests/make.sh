#!/bin/bash
# GNU make (out/$objtype, build.sh make) in the 9front guest, in APE's name space as
# packages' builds use it: tests/make/Makefile. Prints "name ok" or "name FAIL ..." each;
# exits 1 unless all pass. Log: build/$objtype/make-test.log.
set -e
TOP=$(cd "$(dirname "$0")/.." && pwd)
. "$TOP/scripts/9space-paths.sh"	# TREE
export objtype=${objtype:-amd64}
export PLAN9=$(cd "${PLAN9:-$TREE}" && pwd)
GNU=${OUTDIR:-$TOP/out}/$objtype/$objtype/gnu/bin
LOG=${BUILD:-$TOP/build}/$objtype/make-test.log
[ -x "$GNU/make" ] || { echo "$0: no $GNU/make (build.sh make)" >&2; exit 1; }
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/extra/$objtype/gnu/bin" "$T/extra/tests"
cp "$GNU/make" "$GNU/ar" "$T/extra/$objtype/gnu/bin/"
cp -r "$TOP/tests/make" "$T/extra/tests/"
cat > "$T/extra/tests/make/run.sh" <<'R'
want() {	# NAME EXPECTED ARGS...
	n=$1 w=$2; shift 2
	g=`make "$@" 2>&1`
	if [ "$g" = "$w" ]; then echo "$n ok"; else echo "$n FAIL: $g"; fi
}
timed() {	# NAME ARGS...: about 2 s, not 8
	n=$1; shift
	s=`date -n`; g=`make "$@" 2>&1`; e=`date -n`; d=$((e-s))
	if [ "$g" = par ] && [ $d -le 5 ]; then echo "$n ok"; else echo "$n FAIL: $d s: $g"; fi
}
want version "GNU Make 4.4.1" -f version.mk
want vars "vars from the shell a.c b.c a.o b.o default yes" vars
want funcs "funcs p.c q.c a.x b.x 3 b.c" funcs
want pattern "pattern made p.o from src/p.c in out" pattern
want eval "two evaluated" two
want sub "sub 1 sub 1" sub
want oneshell "oneshell one" oneshell
want order "order a b" -j4 order
want gen "gen generated" gen
want archive "archive m.o" -s archive ARFLAGS=rc
make uptodate >/dev/null; want uptodate "make: 'uptodate' is up to date." uptodate
timed parallel -j4 par
timed jobserver -j4 parsub
make fail >/dev/null 2>&1; r=$?
if [ $r = 2 ]; then echo status ok; else echo "status FAIL: $r"; fi
R
echo 'all: ; @echo GNU Make $(MAKE_VERSION)' > "$T/extra/tests/make/version.mk"
cd "$PLAN9"
MEM=${MEM:-1024} CMDWAIT=${CMDWAIT:-120} QEMU_EXTRA="-smp ${SMP:-4} $QEMU_EXTRA" UFS_EXTRA=$T/extra \
	bash sys/src/build/host/guest/boot-cli.sh ramfs "mkdir /tmp/make; dircp /tests/make /tmp/make" \
	"bind -b /rc/bin/ape /bin; bind -b /$objtype/bin/ape /bin; bind -b /$objtype/gnu/bin /bin" \
	"cd /tmp/make" "/bin/sh run.sh" > "$T/log" 2>&1 || true
tr -d '\r' < "$T/log" > "$LOG"
names='version vars funcs pattern eval sub oneshell order gen archive uptodate parallel jobserver status'
grep -E "^(${names// /|}) (ok|FAIL)" "$LOG" || true
[ "$(grep -cE "^(${names// /|}) ok" "$LOG")" = $(wc -w <<< "$names") ] || { echo "make: not all ok ($LOG)" >&2; exit 1; }
echo "$objtype: make ok"
