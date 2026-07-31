#!/usr/bin/env bash
# KeyFlow development environment setup for Linux cloud agents and macOS workstations.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SWIFT_VERSION="5.10.1"
SWIFT_INSTALL_DIR="/opt/swift"

install_swift_linux() {
  if command -v swift >/dev/null 2>&1; then
    echo "[setup] Swift already installed: $(swift --version | head -1)"
    return 0
  fi

  if [[ ! -d "$SWIFT_INSTALL_DIR/usr/bin" ]]; then
    echo "[setup] Installing Swift $SWIFT_VERSION for Linux..."
    local tarball="swift-${SWIFT_VERSION}-RELEASE-ubuntu22.04.tar.gz"
    local url="https://download.swift.org/swift-${SWIFT_VERSION}-release/ubuntu2204/swift-${SWIFT_VERSION}-RELEASE/${tarball}"
    curl -fsSL "$url" -o "/tmp/${tarball}"
    sudo tar -xzf "/tmp/${tarball}" -C /opt
    sudo mv "/opt/swift-${SWIFT_VERSION}-RELEASE-ubuntu22.04" "$SWIFT_INSTALL_DIR"
  fi

  export PATH="${SWIFT_INSTALL_DIR}/usr/bin:$PATH"
  if ! grep -q 'SWIFT_INSTALL_DIR' ~/.bashrc 2>/dev/null; then
    echo 'export PATH="/opt/swift/usr/bin:$PATH"' >> ~/.bashrc
  fi
}

install_linux_deps() {
  echo "[setup] Installing Linux build dependencies..."
  sudo apt-get update -qq
  sudo apt-get install -y -qq \
    libncurses6 libncursesw6 libcurl4 libxml2 binutils \
    libc6-dev libedit-dev libsqlite3-0 libuuid1 tzdata curl
}

install_macos_deps() {
  if ! command -v xcodebuild >/dev/null 2>&1; then
    echo "[setup] ERROR: Xcode is required on macOS. Install Xcode 15+ from the App Store."
    exit 1
  fi
  if ! command -v xcodegen >/dev/null 2>&1; then
    echo "[setup] Installing XcodeGen via Homebrew..."
    brew install xcodegen
  fi
  echo "[setup] Generating Xcode project..."
  xcodegen generate
}

case "$(uname -s)" in
  Linux)
    install_linux_deps
    install_swift_linux
    export PATH="${SWIFT_INSTALL_DIR}/usr/bin:$PATH"
    echo "[setup] Generating recognition test fixtures..."
    swift scripts/generate-test-tones.swift
    echo "[setup] Running Swift package tests (Linux subset)..."
    swift test --parallel
  ;;
  Darwin)
    install_macos_deps
    echo "[setup] Building KeyFlow for iOS Simulator..."
    xcodebuild build \
      -scheme KeyFlow \
      -destination 'platform=iOS Simulator,name=iPhone 15' \
      -configuration Debug \
      CODE_SIGNING_ALLOWED=NO
    echo "[setup] Running unit tests..."
    xcodebuild test \
      -scheme KeyFlow \
      -destination 'platform=iOS Simulator,name=iPhone 15' \
      -configuration Debug \
      CODE_SIGNING_ALLOWED=NO
    echo "[setup] Running Swift package tests..."
    swift test --parallel
  ;;
  *)
    echo "[setup] Unsupported platform: $(uname -s)"
    exit 1
  ;;
esac

echo "[setup] Development environment is ready."
