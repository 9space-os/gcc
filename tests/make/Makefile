# tests/make.sh: what packages' Makefiles use of GNU make; each target prints one line
SHELLOUT := $(shell echo from the shell)
LIST = a.c
LIST += b.c
OBJS := $(LIST:.c=.o)
UNSET ?= default
ifeq ($(SHELLOUT),from the shell)
COND = yes
else
COND = no
endif
define TWO
two: ; @echo two $(1)
endef
$(eval $(call TWO,evaluated))

.PHONY: sub
all: vars funcs pattern two sub oneshell order
vars:
	@echo vars "$(SHELLOUT)" "$(LIST)" "$(OBJS)" $(UNSET) $(COND)
funcs:
	@echo funcs $(sort $(notdir $(wildcard src/*.c))) $(patsubst %.c,%.x,$(LIST)) $(words 1 2 3) $(filter-out a.c,$(LIST))
pattern: out/p.o
	@echo pattern `cat out/p.o`
out/%.o: src/%.c | out
	@echo made $(notdir $@) from $< in $(@D) >$@
out:
	@mkdir out
sub:
	@$(MAKE) --no-print-directory -C sub V=1 name
.ONESHELL: oneshell
oneshell:
	@x=one
	echo oneshell $$x
order: b
	@echo order `cat log`
a: ; @sleep 1; echo a >>log
b: a ; @echo b >>log
include gen.mk
gen.mk:
	@echo 'GEN = generated' >$@
gen: ; @echo gen $(GEN)

# -j: four sleeps of 2 s, in the top make and in a sub-make (the jobserver)
par: p1 p2 p3 p4 ; @echo par
p1 p2 p3 p4: ; @sleep 2
parsub: ; @$(MAKE) --no-print-directory par

fail: ; @exit 3
archive: lib.a(m.o)
	@echo archive `$(AR) t lib.a`
m.o: ; @echo member >$@
uptodate: src/p.c ; @echo rebuilt; touch $@
