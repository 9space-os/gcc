# 9front-gcc

GCC 16.2.0, Binutils 2.47 and GNU make 4.4.1 for 9front amd64, 386, arm64 and riscv64 (targets
`x86_64-pc-plan9`, `i686-pc-plan9`, `aarch64-pc-plan9`, `riscv64-unknown-plan9`),
built on Linux as a Canadian cross against the gcc-built 9front tree
(`PLAN9`, default `TREE` of 9space's `dist/paths.env`, main's tree, which builds
riscv64 too). The result, `out/$objtype`, is the tree
`/$objtype/gnu` of an installed system; the tree's `sys/src/build/host/guest/mkiso.sh`
puts it on the install CD (`sys/src/build/host/guest/boot/gnuproto`). In 9space,
`dist/bin/build-toolchains` runs the stages below for amd64, 386 and arm64, and
for riscv64 when named (the wiki's Building page).

Log of the port: `NOTES.md`.

## Build

    ./fetch.sh            # sources to src/ (GNU's signatures; sha256.txt), patches applied
    ./build.sh cross      # Linux -> 9front: binutils, gcc (C, C++), libgcc, libstdc++ -> build/$objtype/cross
    ./build.sh hostlibs   # gmp, mpfr, mpc for 9front                                   -> build/$objtype/hostlibs
    ./build.sh native     # binutils, gcc (C, C++) and GNU make that run on 9front      -> out/$objtype
    ./build.sh make       # GNU make alone (part of native)

`objtype=386`, `objtype=arm64` or `objtype=riscv64` before any of them for those (default amd64); build directories
are `build/$objtype`. Needs the 9front tree built for that architecture
(`CC=gcc ARCH=amd64 sys/src/cmd/build/build.exe`), with gcc's APE (the branch
`gcc`: C99, POSIX.1-2008 and pthreads in APE itself, `sys/src/ape/lib/ap/gnu`,
`sys/src/ape/lib/musl`).

## Tests

    [objtype=386|arm64|riscv64] tests/cross.sh        # cross-compiled C (APE, native Plan 9, C99/POSIX: c99*.c, pthread.c) and C++ (cxx*.cc, eh.cc) run in the 9front guest
    [objtype=386|arm64|riscv64] tests/native.sh       # /$objtype/gnu/bin/gcc and g++ compile and run them in the guest; same code as the cross compilers
    [objtype=386|arm64|riscv64] tests/make.sh         # /$objtype/gnu/bin/make in the guest: tests/make/Makefile, -j and the jobserver

## Layout

- `patches/{gcc,binutils}.patch`: the target. `src/gcc` and `src/binutils` are
  git repositories with the tag `pristine` (the tarball); change them there and
  write the patches with `./patches.sh`. GNU make needs no patch.
- What APE lacks of C99/C11/POSIX.1-2008 for gcc (the former `compat/`,
  `libapecompat.a`) is in the 9front tree's APE now: its headers' parts for gcc
  (`#if defined(__GNUC__)`), `sys/src/ape/lib/ap/gnu` and musl's part
  (`sys/src/ape/lib/musl`) in `libap.a`. The driver links `-lbsd -lap`.

## Using it on 9front

    bind -a /amd64/gnu/bin /bin                # after /bin: GNU's cpp, size, strip would hide Plan 9's
    gcc -o hello hello.c                       # POSIX over APE: -D_POSIX_SOURCE, -lbsd -lap
    gcc -nostdinc -I/amd64/include -I/sys/include -fplan9-extensions -fno-builtin -c prog.c
    gcc -nostdlib -o prog prog.o -L/amd64/lib.gcc -lc -lgcc     # native Plan 9 C
    g++ -o prog prog.cc                        # C++: libstdc++ over APE, exceptions

GNU make is for foreign packages' Makefiles. It runs recipes with `/bin/sh`, so it wants
APE's name space (`ape/psh`) with `/$objtype/gnu/bin` bound before APE's `make`
(`bind -b`).

What gcc's APE has beyond kencc's: C99's `<math.h>` (float,
long double, `round`, `fma`, ...), `<fenv.h>`, `<complex.h>`, `<float.h>` with
gcc's values; C99's printf and scanf (`%Lf`, `%a`, `hh`/`j`/`z`/`t`, C99's
`snprintf` result), `strtof`, `strtold`; `<wchar.h>` and `<wctype.h>` with a 32-bit
`wchar_t` in UTF-8, wide I/O; `clock_gettime` (`CLOCK_MONOTONIC` from
`/dev/bintime`), `nanosleep`, `usleep`, `pread`; `<pthread.h>` (a thread is a
proc, `rfork(RFMEM)`), `poll`, `mmap`, `aligned_alloc`. A program starts like on other POSIX systems: x87 and SSE
exceptions masked, x87 at 64-bit precision (9front's kernel traps on divide by
zero and rounds to 53 bits). APE's stdio is not thread-safe: threads that share
a FILE serialize themselves.

C++: libstdc++ over that, with threads (`std::thread`, `thread_local` by
emutls), wide streams, `<format>`, `steady_clock`; only the "C" locale. Static
constructors run from `__wrap_main`, and `crtbegin.o` registers the unwind tables
for exceptions.

C defaults to gnu17 (APE's headers are K&R in places). BSD functions and
sockets: `-D_BSD_EXTENSION`, as with pcc. gcc ignores `#pragma lib`: name the
libraries.

## mk with gcc: gccmk

    cd /sys/src/cmd/hoc && gccmk install        # 9front's mkfile, gcc instead of 6c/6a/6l

`gccmk` is the tree's `ccmk(1)` with `CC=gcc` (`/rc/bin/ccmk`, its wrappers in
`/sys/lib/ccmk`; `clangmk` is the same with clang): mk with the native compiler,
the flags and tools of the tree's build tool (`build -flags`). It came from this
repository's `plan9/` (`build.sh plan9`) and moved into the tree on 2026-12-09
(NOTES.md).
