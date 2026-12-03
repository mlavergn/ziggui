###############################################
#
# Makefile — ziggui
#
# `make` builds, formats and tests, then builds this platform's gallery app
# (`make macos`, `make linux` or `make windows`); `make validate` is the
# pre-commit gate.
#
###############################################

# Optional include to extend the makefile targets
-include ../styleguide/Makefile.in

.DEFAULT_GOAL := all

.PHONY: all build dist app app-install install macos linux linux-deb windows targets

# ---------------------------------------------
# Configuration
# ---------------------------------------------

# The released version, read from build.zig.zon (the source of truth). Only
# `tag` reads it, so `=` defers the sed until then (Windows has no sed).
VERSION = $(shell sed -n -E 's/^[[:space:]]*\.version[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' build.zig.zon)

# The Zig compiler: `make app ZIG=C:/zig-0.17.1/zig.exe` picks one.
ZIG ?= zig

# The host's OS, for `app` and the platform targets (Windows has no uname).
ifeq ($(OS),Windows_NT)
HOST_OS := Windows
else
HOST_OS := $(shell uname -s)
endif

# The platform target `make` runs on this host: macos, linux or windows (none
# on an OS SDL3 is not built for).
ifeq ($(HOST_OS),Darwin)
HOST_PLATFORM := macos
else ifeq ($(HOST_OS),Linux)
HOST_PLATFORM := linux
else ifeq ($(HOST_OS),Windows)
HOST_PLATFORM := windows
else
HOST_PLATFORM :=
endif

# The CPUs `make linux`, `make linux-deb` and `make windows` build for, each
# into zig-out/<target>: `make linux-deb LINUX_ARCHS=aarch64` for one. Linux
# is against glibc, since SDL loads X11, Wayland and GL at run time, which a
# static musl binary cannot; Windows is mingw, the checked toolchain.
LINUX_ARCHS ?= x86_64 aarch64
WINDOWS_ARCHS ?= x86_64 aarch64

# The oldest glibc `make linux-deb` links against: the packages' libc6 and
# glibc requirement in package.zon, kept in step with it. Built against its
# symbols, a newer one fails to link rather than raising the floor unseen.
LINUX_GLIBC := 2.30

# The gallery's macOS app bundle, under the install prefix (`zig build
# gallery-app`), named for package.zon's `product_name` (the source of truth).
# Only the macOS targets read it, so `=` defers the sed until then.
GALLERY_NAME = $(shell sed -n -E 's/^[[:space:]]*\.product_name[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' package.zon)
GALLERY_BUNDLE = $(GALLERY_NAME).app
GALLERY_APP = zig-out/$(GALLERY_BUNDLE)

# Where `make app-install` puts the gallery's bundle: `make app-install APP_DIR=/Applications`.
APP_DIR ?= $(HOME)/Applications

# The Zig source roots `format` and `lint` walk (see ../styleguide/Makefile.in).
ZIG_DIRS := src gallery build

# ---------------------------------------------
# Primary workflows
# ---------------------------------------------

# Build, format, and test, then build this platform's gallery app.
all: build format test $(HOST_PLATFORM)
	@echo "done"

# ---------------------------------------------
# Build
# ---------------------------------------------

# Build the library.
build:
	$(ZIG) build

# Build optimized for release.
dist:
	$(ZIG) build --release=fast

# Build the ziggui module (`build`), then build and launch the gallery (every
# ziggui component, with theme and light/dark switchers) in a window. SDL3 is
# fetched and built by Zig on first use. ReleaseFast because the software
# fallback is ~10x slower in Debug.
# On macOS it is built as $(GALLERY_APP) and opened with `open`, so it
# launches as an app (its name, icon and menu from the bundle; unsigned, the
# linker signing the executable ad hoc); elsewhere it runs directly.
# Pass arguments with `make app ARGS="--dark"`.
app: build
ifeq ($(HOST_OS),Darwin)
	$(ZIG) build gallery-app -Doptimize=ReleaseFast
	open -n "$(GALLERY_APP)" --args $(ARGS)
else
	$(ZIG) build gallery -Doptimize=ReleaseFast
	$(ZIG) build run-gallery -Doptimize=ReleaseFast -- $(ARGS)
endif

# Build the gallery's bundle as `app` does and copy it to $(APP_DIR),
# replacing any older copy (unsigned, as built). macOS only.
app-install:
ifeq ($(HOST_OS),Darwin)
	$(ZIG) build gallery-app -Doptimize=ReleaseFast
	install -d "$(APP_DIR)"
	rm -rf "$(APP_DIR)/$(GALLERY_BUNDLE)"
	cp -R "$(GALLERY_APP)" "$(APP_DIR)/"
	@echo "installed $(APP_DIR)/$(GALLERY_BUNDLE)"
else
	@echo "❌ make app-install copies the gallery's macOS bundle; on $(HOST_OS) use make app"; exit 1
endif

# The name `app-install` had before.
install: app-install

# ---------------------------------------------
# Platforms
# ---------------------------------------------

# Each builds the gallery as that platform's app, ReleaseFast: the check that
# the platform's SDL runtime code compiles and links, since `build` and `test`
# never reach it. `make` runs the host's.

# The macOS app bundle, $(GALLERY_APP) (Apple silicon). Cocoa, AVFoundation
# and WebKit compile only on a Mac.
macos:
ifeq ($(HOST_OS),Darwin)
	$(ZIG) build gallery-app -Doptimize=ReleaseFast
	@echo "built $(GALLERY_APP)"
else
	@echo "❌ make macos needs a Mac (the macOS frameworks); on $(HOST_OS) use make linux or make windows"; exit 1
endif

# Every CPU's Linux app, packages, and Windows app; the per-CPU rules below.
linux: $(addprefix linux-,$(LINUX_ARCHS))
linux-deb: $(addprefix linux-deb-,$(LINUX_ARCHS))
windows: $(addprefix windows-,$(WINDOWS_ARCHS))

# One CPU's rules, declared for each in LINUX_ARCHS and WINDOWS_ARCHS (explicit
# rules: make 3.81, macOS's, could match `linux-%` before `linux-deb-%`).
#
# linux-<cpu>: the Linux app under zig-out/<cpu>-linux-gnu: bin/ and share/
# (its desktop entry and icon), to copy into a prefix such as ~/.local.
#
# linux-deb-<cpu>: the Linux app as packages, under
# zig-out/<cpu>-linux-gnu/package: a .deb (and an .rpm beside it) installing
# the gallery, its desktop entry and icon under /usr, and its fixtures under
# /usr/share/ziggui-gallery, where the packaged gallery reads them. Linked
# against glibc $(LINUX_GLIBC). Unsigned; built on any host. What the package
# says of itself is package.zon's.
define LINUX_RULES
.PHONY: linux-$(1) linux-deb-$(1)
linux-$(1):
	$$(ZIG) build gallery-app -Doptimize=ReleaseFast -Dtarget=$(1)-linux-gnu --prefix zig-out/$(1)-linux-gnu
	@echo "built zig-out/$(1)-linux-gnu/bin"

linux-deb-$(1):
	$$(ZIG) build package -Doptimize=ReleaseFast -Dtarget=$(1)-linux-gnu.$$(LINUX_GLIBC) -Dgallery-data=/usr/share/ziggui-gallery --prefix zig-out/$(1)-linux-gnu
	@echo "built zig-out/$(1)-linux-gnu/package"
endef

# windows-<cpu>: the Windows app under zig-out/<cpu>-windows/bin.
define WINDOWS_RULES
.PHONY: windows-$(1)
windows-$(1):
	$$(ZIG) build gallery-app -Doptimize=ReleaseFast -Dtarget=$(1)-windows --prefix zig-out/$(1)-windows
	@echo "built zig-out/$(1)-windows/bin"
endef

$(foreach cpu,$(LINUX_ARCHS),$(eval $(call LINUX_RULES,$(cpu))))
$(foreach cpu,$(WINDOWS_ARCHS),$(eval $(call WINDOWS_RULES,$(cpu))))

# List every target Zig can build for.
targets:
	$(ZIG) targets

# ---------------------------------------------
# Test
# ---------------------------------------------

# Run the unit test suite.
test:
	$(ZIG) build test --summary all

# ---------------------------------------------
# Documentation
# ---------------------------------------------

# Build the API docs and serve them locally.
docs:
	$(ZIG) build docs
	open "http://127.0.0.1:8080" &
	python3 -m http.server -b 127.0.0.1 8080 -d zig-out/docs

# ---------------------------------------------
# Release
# ---------------------------------------------

# Tag the build.zig.zon version (e.g. 1.0.0) and push it.
tag:
	@test -n "$(VERSION)" || { echo "❌ could not read .version from build.zig.zon"; exit 1; }
	git tag -a "$(VERSION)" -m "$(VERSION)"
	git push
	git push --tags

# ---------------------------------------------
# Environment
# ---------------------------------------------

# Open the working copy in SourceTree.
st:
	open -a SourceTree .

# Open the project in the editor.
open:
	code .

# Open the repository on GitHub.
github:
	open "https://github.com/mlavergn/ziggui"

# Clone a fresh working copy.
clone:
	git clone git@github.com:mlavergn/ziggui.git

# Start Claude Code here.
claude:
	claude

# ---------------------------------------------
# Housekeeping
# ---------------------------------------------

# Remove every build artifact.
clean:
	rm -rf .zig-cache
	rm -rf zig-out
