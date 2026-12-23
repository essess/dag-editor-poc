.RECIPEPREFIX := >
CC      ?= cc
AR      ?= ar
CFLAGS  := -std=c11 -Wall -Wextra -O2 -Ivm
ODIN    ?= odin

VM_SRC  := vm/vm.c
VM_OBJ  := build/vm.o
VM_LIB  := build/libdgb_vm.a

APP_OUT := build/dag-editor
ODIN_SRC := $(shell find src -name '*.odin')
ODIN_FLAGS := -out:$(APP_OUT) -extra-linker-flags:"-Lbuild -ldgb_vm"

.PHONY: all run clean vm

all: $(APP_OUT)

vm: $(VM_LIB)

build:
>mkdir -p build

$(VM_OBJ): $(VM_SRC) vm/vm.h vm/bytecode.h | build
>$(CC) $(CFLAGS) -c $(VM_SRC) -o $(VM_OBJ)

$(VM_LIB): $(VM_OBJ)
>$(AR) rcs $(VM_LIB) $(VM_OBJ)

$(APP_OUT): $(VM_LIB) $(ODIN_SRC) | build
>$(ODIN) build src $(ODIN_FLAGS)

run: all
>./$(APP_OUT)

clean:
>rm -rf build
