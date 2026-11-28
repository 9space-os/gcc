#!/bin/bash
# Build the gcc toolchain for 9front in stages (README.md):
#
#   cross     binutils and gcc (C, C++) on Linux for the target,
#             with libgcc and libstdc++ over APE   -> build/$objtype/cross
#   hostlibs  gmp, mpfr, mpc for 9front            -> build/$objtype/hostlibs
#   native    binutils and gcc that run on 9front  -> out/$objtype
#   plan9     gccmk: mk with gcc on 9front (plan9/) -> out/$objtype
#
# objtype=amd64 (default): x86_64-pc-plan9; objtype=386: i686-pc-plan9;
# objtype=riscv64: riscv64-unknown-plan9; objtype=arm64: aarch64-pc-plan9.
# usage: [objtype=386|riscv64|arm64] build.sh stage...    (BUILD: build directory, default
#        build; OUTDIR: where native and plan9 go, default out; PLAN9: the 9front tree, default
#        TREE of paths.env (tree); for riscv64 TREE_RISCV (tree-riscv), the branch with the port)
set -e
TOP=$(cd "$(dirname "$0")" && pwd)
. "$TOP/scripts/9space-paths.sh"	# TREE, TREE_GCC, GCC_DIR, ... (the distribution's paths.env)
export objtype=${objtype:-amd64}
case $objtype in
amd64)	TARGET=x86_64-pc-plan9 ARCHCONF=() ;;
# the tree's 386 code: -march=pentium (386/cflags.json)
386)	TARGET=i686-pc-plan9 ARCHCONF=(--with-arch=pentium) ;;
# the tree's riscv64 code (riscv64/cflags.json)
riscv64)	TARGET=riscv64-unknown-plan9
	ARCHCONF=(--with-arch=rv64gc --with-abi=lp64d --with-cmodel=medany)
	# the port is on the tree's branch riscv: its worktree (dist/bin/repos --worktrees=riscv)
	if [ -z "$PLAN9" ]; then
		[ -d "$TREE_RISCV" ] || { echo "build.sh: riscv64 needs the tree's branch riscv in $TREE_RISCV: dist/bin/repos --worktrees=riscv (or PLAN9=its tree)" >&2; exit 1; }
		PLAN9=$TREE_RISCV
	fi ;;
# the tree's arm64 code (arm64/cflags.json: armv8-a, signed char, no outline atomics)
arm64)	TARGET=aarch64-pc-plan9 ARCHCONF=() ;;
*)	echo "build.sh: objtype=$objtype: no target" >&2; exit 1 ;;
esac
export PLAN9=${PLAN9:-$(cd "$TREE" && pwd)}
PLAN9=$(cd "$PLAN9" && pwd)
SRC=$TOP/src
B=${BUILD:-$TOP/build}/$objtype
SYSROOT=$B/sysroot
CROSS=$B/cross
J=${J:-$(nproc)}
export PATH=$CROSS/bin:$PATH

# common to every gcc we build: what 9front has and does not have
GCC_CONF=(
	--target=$TARGET
	--with-native-system-header-dir=/sys/include/ape
	--disable-shared --enable-threads=posix --disable-tls --disable-nls
	--disable-lto --disable-plugin --disable-multilib --disable-fixincludes
	--without-isl --without-zstd --disable-libssp --disable-libquadmath
	--disable-libgomp --disable-libatomic --disable-libsanitizer
	--disable-libitm --disable-libvtv --disable-gcov --disable-libcc1
	--disable-bootstrap --enable-initfini-array
	"${ARCHCONF[@]}"
)
# libstdc++ over APE (cross and native): threads are APE's pthreads
# (gcc --enable-threads=posix; thread_local by emutls,
# --disable-tls), only the "C" locale (generic); the clocks
# (steady_clock), nanosleep, sched_yield of APE checked by linking
# (=yes; auto tries only on known systems)
LIBSTDCXX_CONF=(
	--enable-clocale=generic --disable-libstdcxx-pch
	--enable-libstdcxx-time=yes
	--disable-libstdcxx-filesystem-ts
	--disable-libstdcxx-backtrace --disable-libstdcxx-verbose
)
BINUTILS_CONF=(
	--target=$TARGET
	--disable-nls --disable-werror --disable-gdb --disable-gdbserver
	--disable-sim --disable-gprofng --disable-gprof --disable-libdecnumber
	--disable-readline --disable-plugins --disable-shared --without-zstd
	--without-debuginfod
)

log(){ echo "== $*"; }
# conf dir srcdir args...: configure in $B/dir, again (from scratch)
# when the arguments differ from the last time's ($d.args; a tree
# configured before there were such files is taken as it is)
conf(){
	local d=$B/$1 s=$2; shift 2
	[ -f "$d/Makefile" ] && [ ! -f "$d.args" ] && printf '%s\n' "$@" > "$d.args"
	if [ -f "$d/Makefile" ] && [ "$(printf '%s\n' "$@")" != "$(cat "$d.args")" ]; then
		log "${d##*/}: configure arguments changed, reconfiguring"
		rm -rf "$d"
	fi
	mkdir -p "$d"
	if [ ! -f "$d/Makefile" ]; then
		printf '%s\n' "$@" > "$d.args"
		(cd "$d" && "$s/configure" "$@") > "$d.configure.log" 2>&1 ||
			{ tail -30 "$d.configure.log"; echo "configure $d failed: $d.configure.log" >&2; exit 1; }
	fi
}
# mk dir log targets...
mk(){
	local d=$B/$1 l=$B/$1.$2.log; shift 2
	(cd "$d" && make -j"$J" "$@") > "$l" 2>&1 ||
		{ tail -40 "$l"; echo "make $* in $d failed: $l" >&2; exit 1; }
}

cross(){
	bash "$TOP/sysroot.sh" "$SYSROOT"
	log "cross binutils"
	conf cross-binutils "$SRC/binutils" --prefix="$CROSS" --with-sysroot="$SYSROOT" "${BINUTILS_CONF[@]}"
	mk cross-binutils all all
	mk cross-binutils install install
	log "cross gcc"
	conf cross-gcc "$SRC/gcc" --prefix="$CROSS" --with-sysroot="$SYSROOT" \
		--enable-languages=c,c++ "${GCC_CONF[@]}" "${LIBSTDCXX_CONF[@]}"
	mk cross-gcc all-gcc all-gcc
	mk cross-gcc install-gcc install-gcc
	log "cross libgcc"
	mk cross-gcc all-target-libgcc all-target-libgcc
	mk cross-gcc install-target-libgcc install-target-libgcc
	log "cross libstdc++"
	mk cross-gcc all-target-libstdc++-v3 all-target-libstdc++-v3
	mk cross-gcc install-target-libstdc++-v3 install-target-libstdc++-v3
}

HOSTLIBS=$B/hostlibs

hostlibs(){
	local common=(--host=$TARGET --prefix="$HOSTLIBS" --disable-shared --enable-static)
	# gnu17: gmp 6.3's configure tests use K&R declarations, an error in
	# gcc 16's default C23; APE's feature macros come from the driver
	export CC=$TARGET-gcc CFLAGS="-O2 -g -std=gnu17"
	log "hostlibs gmp"
	conf hostlibs-gmp "$SRC/gmp" "${common[@]}" --disable-assembly --disable-cxx
	mk hostlibs-gmp all all
	mk hostlibs-gmp install install
	log "hostlibs mpfr"
	conf hostlibs-mpfr "$SRC/mpfr" "${common[@]}" --with-gmp="$HOSTLIBS" --disable-thread-safe
	mk hostlibs-mpfr all all
	mk hostlibs-mpfr install install
	log "hostlibs mpc"
	conf hostlibs-mpc "$SRC/mpc" "${common[@]}" --with-gmp="$HOSTLIBS" --with-mpfr="$HOSTLIBS"
	mk hostlibs-mpc all all
	mk hostlibs-mpc install install
	unset CC CFLAGS
}

# binutils and gcc that run on 9front, installed as on the system
# (/$objtype/gnu) under out/$objtype; the cross toolchain compiles them,
# its libgcc build uses the sysroot's headers (--with-build-sysroot)
OUT=${OUTDIR:-$TOP/out}/$objtype
# relinkstale DIR...: the programs linked over APE in DIR (static ELF, no
# PT_INTERP: not the build's own Linux tools) older than the tree's libap.a
# go, so that make links them again.  make knows libap.a as no dependency:
# after a fix in libap it relinked nothing, install-strip gave the old
# programs a new time and stage-dist's apefresh took them for fresh
# (2026-11-28: ld carried APE's old abort)
relinkstale(){
	local ap=$PLAN9/$objtype/lib.gcc/ape/libap.a d f n=0
	for d in "$@"; do
		[ -d "$B/$d" ] || continue
		while IFS= read -r f; do
			head -c 4 "$f" 2>/dev/null | grep -q $'^\x7fELF' || continue
			readelf -lW "$f" 2>/dev/null | grep -q INTERP && continue
			rm -f "$f"; n=$((n + 1))
		done < <(find "$B/$d" -type f -perm -u+x ! -newer "$ap")
	done
	[ $n = 0 ] || log "relinking $n programs older than $ap"
}

native(){
	local host=(--build=$(cc -dumpmachine) --host=$TARGET --prefix=/$objtype/gnu)
	# the tree's APE archive from its headers as they are (else the programs
	# break: a struct of the headers, another of libap.a)
	"$TOP/scripts/tree-current.sh" "$PLAN9" $objtype
	relinkstale native-binutils native-gcc
	log "native binutils"
	conf native-binutils "$SRC/binutils" "${host[@]}" "${BINUTILS_CONF[@]}"
	mk native-binutils all all
	mk native-binutils install install-strip DESTDIR="$OUT"
	log "native gcc"
	# AC_C_BIGENDIAN finds no answer in a Canadian build (libdecnumber,
	# libcpp): every target is little-endian
	export ac_cv_c_bigendian=no
	# libcody assumes sockets on every __unix__; APE's are not POSIX's
	# (opt-in with _BSD_EXTENSION, int lengths and results)
	export CXXFLAGS="-g -O2 -DCODY_NETWORKING=0"
	# the target libraries are built with the cross compiler; without
	# -nostdinc++ libstdc++'s configure sees the cross libstdc++'s
	# installed headers (an empty <fenv.h> wrapper: "fenv.h usability...
	# yes"), as the cross build's own xgcc -nostdinc++ does not
	conf native-gcc "$SRC/gcc" "${host[@]}" --with-build-sysroot="$SYSROOT" \
		CXX_FOR_TARGET="$TARGET-g++ -nostdinc++" \
		--with-gmp="$HOSTLIBS" --with-mpfr="$HOSTLIBS" --with-mpc="$HOSTLIBS" \
		--enable-languages=c,c++ "${GCC_CONF[@]}" "${LIBSTDCXX_CONF[@]}"
	mk native-gcc all all
	mk native-gcc install install-strip DESTDIR="$OUT"
}

# gccmk and its wrappers (plan9/) into /$objtype/gnu: mk on 9front with
# the native gcc, with the flags of the tree's build ($PLAN9/$objtype/
# cflags.json, gcc.json, ape.json; the libraries a program manifest
# links; each kernel's manifest, sys/src/9/*/build.json), one argument
# per line for the wrappers' lib.rc
plan9(){
	local d=$OUT/$objtype/gnu/plan9 O
	case $objtype in amd64) O=6 ;; 386) O=8 ;; riscv64) O=j ;; arm64) O=7 ;; esac
	log "gccmk"
	rm -rf "$d"
	mkdir -p "$d/bin" "$OUT/$objtype/gnu/bin"
	cp "$TOP"/plan9/lib.rc "$d/"
	cp "$TOP"/plan9/bin/* "$d/bin/"
	cp -r "$TOP"/plan9/aux "$d/"
	# kencc's names too (mkfiles that build their tools with $cputype^c, cmd/jpg):
	# in gccmk's namespace they are gcc
	for t in c:gcc-cc l:gcc-ld a:gcc-as; do
		printf '#!/bin/rc\n# gccmk: %s is %s\nexec %s $*\n' "$O${t%%:*}" "${t#*:}" "${t#*:}" > "$d/bin/$O${t%%:*}"
		chmod +x "$d/bin/$O${t%%:*}"
	done
	cp "$TOP"/plan9/gccmk "$OUT/$objtype/gnu/bin/"
	# APEGNU: gcc-only APE parts of the tree (ape/lib/devdraw's mkfile) take -D_APE_GNU from it; under kencc it is empty
	printf '</sys/src/mkfile.proto\n\nCC=gcc-cc\nLD=gcc-ld\nO=%s\nAS=gcc-as\nAPEGNU=-D_APE_GNU\n' $O > "$d/mkfile"
	python3 - "$PLAN9" "$objtype" "$d" <<'PY'
import json, os, sys
root, objtype, d = sys.argv[1:]
def expand(f):
	"""a manifest's path as build.exe expands it for gcc: $ARCH, $CCRT (gcc's
	runtime, libgcc.a)"""
	return f.replace('/$ARCH', '/' + objtype).replace('$CCRT', 'libgcc.a')
def flags(name, key):
	out = []
	for e in json.load(open(os.path.join(root, objtype, name))):
		out += e.get(key, [])
	return [expand(f) for f in out]
def libs(manifest):
	e = json.load(open(os.path.join(root, manifest)))[0]
	return [expand(f) for f in e['Libs'] if not f.startswith('--')]
cflags = flags('cflags.json', 'Cflags') + flags('gcc.json', 'Cflags')
# the build tool's assembler flags: the C flags for the machine
asflags = [f for f in cflags if f.startswith(('-m', '-fzero', '-fcommon')) or f == '-fno-pie']
ldflags = ['--entry=_main'] + flags('cflags.json', 'Oflags')
lists = {
	'cflags': cflags,
	'apeflags': flags('ape.json', 'Cflags'),
	'asflags': asflags,
	'ldflags': ldflags,
	# and the machine's (386: libgcc.a, 64-bit division)
	'libs': libs('sys/src/cmd/cmds.json') + flags('cflags.json', 'Libs'),
	'apelibs': libs('sys/src/ape/cmd/cmds.json') + flags('cflags.json', 'Libs'),
}
def write(dir, lists):
	os.makedirs(dir, exist_ok=True)
	for name, words in lists.items():
		with open(os.path.join(dir, name), 'w') as f:
			f.write(''.join(w + '\n' for w in words))
write(d, lists)
# the kernels of this machine (their manifests sys/src/9/*/build.json),
# for gccmk in a kernel's directory (lib.rc: kernel/$CONF): the build
# tool's C flags for a kernel (-std=c11 and the manifest's), the
# assembler's subset of them, the link's Oflags and Libs (klib*.a)
k9 = os.path.join(root, 'sys/src/9')
def merged(e, key):
	"""an entry's key with its Include files' after it, as build.exe merges
	them (/$ARCH/kernel.$TOOLSET.json, sys/src/9/$TOOLSET.json: gcc's)"""
	out = list(e.get(key, []))
	for inc in e.get('Include', []):
		f = os.path.join(root, inc.replace('$ARCH', objtype).replace('$TOOLSET', 'gcc').lstrip('/'))
		for i in json.load(open(f)):
			out += merged(i, key)
	return out
for kd in sorted(os.listdir(k9)):
	m = os.path.join(k9, kd, 'build.json')
	if not os.path.isfile(m):
		continue
	for e in json.load(open(m)):
		if 'Kernel' not in e or not e.get('Install', '').startswith('/' + objtype + '/'):
			continue
		conf = os.path.basename(e['Kernel']['ConfFile'])
		kc = ['-std=c11'] + [expand(f) for f in merged(e, 'Cflags')]
		write(os.path.join(d, 'kernel', conf), {
			'cflags': kc,
			'asflags': [f for f in kc if f.startswith(('-m', '-fzero', '-fcommon')) or f == '-fno-pie'],
			'ldflags': merged(e, 'Oflags'),
			'libs': [expand(f) for f in e.get('Libs', [])],
		})
PY
}

[ $# -gt 0 ] || { sed -n '2,11s/^# \{0,1\}//p' "$0"; exit 1; }
for s; do
	case $s in
	cross) cross ;;
	hostlibs) hostlibs ;;
	native) native ;;
	plan9) plan9 ;;
	*) echo "build.sh: unknown stage $s" >&2; exit 1 ;;
	esac
done
