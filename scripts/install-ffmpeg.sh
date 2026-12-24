#!/bin/bash
set -euo pipefail

# Homebrew no longer publishes Intel macOS bottles for ffmpeg or dav1d.
case "$(uname -m)" in
    x86_64)
        arch=x64
        ffmpeg=929b375c1182d956c51f7ac25e0b2b0411fb01f6f407aa15c9758efeb4242106
        ffprobe=d4da574d6e2e197bd259b47d69cf262df9e312af24ad960444f6d806d3d4c186
        ;;
    arm64)
        arch=arm64
        ffmpeg=8923876afa8db5585022d7860ec7e589af192f441c56793971276d450ed3bbfa
        ffprobe=d986a8ec7b030899fe66a8a288ed809a3543338705a3ce178cfb85869c5d80be
        ;;
    *) echo "Unsupported macOS architecture: $(uname -m)" >&2; exit 1 ;;
esac

bin=$(mktemp -d "$RUNNER_TEMP/ffmpeg.XXXXXXXX")
cd "$bin"
for tool in ffmpeg ffprobe; do
    curl -fsSL "https://github.com/eugeneware/ffmpeg-static/releases/download/b6.1.1/$tool-darwin-$arch.gz" -o "$tool.gz"
    echo "${!tool}  $tool.gz" | shasum -a 256 -c -
    gunzip "$tool.gz"
    chmod +x "$tool"
done
echo "$bin" >> "$GITHUB_PATH"
