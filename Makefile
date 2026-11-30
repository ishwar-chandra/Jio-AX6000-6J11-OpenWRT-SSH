# JIDU6J11 build kit. See build/README.md.
JOBS ?= $(shell nproc 2>/dev/null || echo 4)

.PHONY: all fetch config image clean dist

all: image

fetch:
	sh build/build.sh fetch

config:
	JOBS=$(JOBS) sh build/build.sh config

image:
	JOBS=$(JOBS) sh build/build.sh build

clean:
	sh build/build.sh clean

# Self-contained recipe archive (excludes work/ and dist/).
dist:
	tar -czf jidu6j11-build-kit.tar.gz \
		--exclude=./work --exclude=./dist --exclude=./.git .