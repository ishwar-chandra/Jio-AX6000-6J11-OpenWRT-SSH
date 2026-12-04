# JIDU6J11 build kit. See build/README.md.
JOBS ?= $(shell nproc 2>/dev/null || echo 4)

.PHONY: all fetch config image clean dist verify

all: image

fetch:
	sh build/build.sh fetch

config:
	JOBS=$(JOBS) sh build/build.sh config

image:
	JOBS=$(JOBS) sh build/build.sh build

clean:
	sh build/build.sh clean

# Re-check dist/ artifacts against the boot layout the device accepts.
verify:
	@files="$$(ls dist/*.ubi dist/*.bin 2>/dev/null)"; \
	if [ -z "$$files" ]; then \
		echo "no dist/*.ubi or dist/*.bin to verify (run make image first)" >&2; \
		exit 1; \
	fi; \
	python3 scripts/verify-image.py $$files

# Self-contained recipe archive (excludes work/ and dist/).
dist:
	tar -czf jidu6j11-build-kit.tar.gz \
		--exclude=./work --exclude=./dist --exclude=./.git .