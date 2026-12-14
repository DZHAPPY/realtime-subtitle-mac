# llama.cpp runtime

- Version: llama.cpp build b12900 (v1.1.0-dev), macOS arm64, Metal
- Source: https://github.com/ggml-org/llama.cpp/releases/tag/b12900
- Archive: `llama-b12900-bin-macos-arm64.tar.gz`
- License: MIT (see `LICENSE`)

This directory contains the `llama-server` binary and the dylibs it needs.
The application copies this directory into `Contents/Resources/llama` at build
time. Model weights are not bundled; they are downloaded on demand by the app.
