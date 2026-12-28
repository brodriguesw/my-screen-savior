SHELL := /bin/bash

RENDER := build/render
SOURCES := Sources/CodeRain.m Tests/Render.m
FRAMEWORKS := -framework Cocoa -framework Metal -framework QuartzCore

.PHONY: test preview

test: $(RENDER)
	./$(RENDER)

$(RENDER): $(SOURCES) Sources/CodeRain.h Makefile
	mkdir -p build
	xcrun clang -fobjc-arc -O2 -Wall -Wextra $(FRAMEWORKS) $(SOURCES) -o $@

preview: $(RENDER)
	@command -v ffmpeg >/dev/null || { echo "Install FFmpeg to export the video." >&2; exit 1; }
	@set -o pipefail; ./$(RENDER) --video | ffmpeg -v error -y \
		-f rawvideo -pixel_format bgra -video_size 1440x810 -framerate 12 -i - \
		-an -c:v libx264 -crf 16 -pix_fmt yuv420p -movflags +faststart build/rain.mp4
	@echo "Wrote build/rain.mp4"
