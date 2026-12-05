# LightWeaver macOS — developer entry points.
#
# Order for a fresh clone:
#   make bootstrap   install the toolchain
#   make mpv         build libmpv.dylib (long: dependency downloads + FFmpeg compile)
#   make build       generate the Xcode project and build the app
#
# `make mpv` must precede anything that resolves the package graph: SwiftPM cannot load
# the Libmpv binary target until its xcframework exists on disk.

.DEFAULT_GOAL := help
.PHONY: help bootstrap hooks mpv mpv-verify mpv-clean generate build release install test lint format check clean

help: ## Show this help
	@grep -hE '^[a-z-]+:.*?## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[1;36m%-14s\033[0m %s\n", $$1, $$2}'

bootstrap: ## Install the build toolchain via Homebrew
	@./Scripts/bootstrap.sh

hooks: ## Install the pre-push lint/test gate (stands in for a CI runner)
	@./Scripts/install-hooks.sh

mpv: ## Build Vendor/mpv/artifacts/Libmpv.xcframework (dynamic, LGPL, arm64)
	@./Vendor/mpv/build.sh

mpv-verify: ## Re-run the linkage and licensing gates on the existing libmpv artifact
	@./Vendor/mpv/build.sh --verify-only

mpv-clean: ## Discard the vendored mpv checkout and artifact
	@rm -rf Vendor/mpv/src Vendor/mpv/artifacts

generate: ## Regenerate LightWeaver.xcodeproj from project.yml
	@./Scripts/generate.sh

build: ## Build the app (Debug)
	@./Scripts/build.sh Debug

release: ## Build the app (Release)
	@./Scripts/build.sh Release

install: ## Build Release and install to /Applications (the primary install path)
	@./Scripts/install.sh

test: ## Run tier-1 tests (in-memory; never takes the screen or input focus)
	@./Scripts/test.sh

lint: ## Lint (warnings are errors)
	@./Scripts/lint.sh

format: ## Apply SwiftLint autocorrections, then lint
	@./Scripts/lint.sh --fix

check: lint test ## What CI runs: lint then tier-1 tests

clean: ## Remove build output (keeps the vendored mpv artifact)
	@rm -rf .build DerivedData LightWeaver.xcodeproj
