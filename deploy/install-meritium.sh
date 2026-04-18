#!/bin/bash
# Meritium Node Installer — one-command setup for new validator nodes
# Usage: curl -sSL https://raw.githubusercontent.com/meritium/meritium/main/deploy/install-meritium.sh | bash
set -euo pipefail

echo "======================================"
echo "  Meritium Node Installer v0.1.0"
echo "======================================"

# Check AVX2
if ! grep -q avx2 /proc/cpuinfo; then
    echo "FATAL: CPU does not support AVX2. Meritium requires x86-64 + AVX2."
    exit 1
fi

# Check RAM
RAM_GB=$(awk '/MemTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo)
if [ "$RAM_GB" -lt 6 ]; then
    echo "WARNING: Only ${RAM_GB}GB RAM. Recommended: 8GB+ for 1 node, 16GB for 2+ nodes."
fi

echo "[OK] CPU: AVX2 supported"
echo "[OK] RAM: ${RAM_GB}GB"

# Swap
if ! swapon --show | grep -q /swapfile; then
    echo "Creating 8GB swap..."
    sudo fallocate -l 8G /swapfile 2>/dev/null || sudo dd if=/dev/zero of=/swapfile bs=1M count=8192
    sudo chmod 600 /swapfile
    sudo mkswap /swapfile
    sudo swapon /swapfile
    echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab > /dev/null
fi
echo "[OK] Swap ready"

# Kernel params
sudo sysctl -w vm.nr_hugepages=512 > /dev/null 2>&1
sudo sysctl -w net.core.rmem_max=62500000 > /dev/null 2>&1
sudo sysctl -w net.core.wmem_max=62500000 > /dev/null 2>&1
echo "[OK] Kernel params set"

# Dependencies
echo "Installing build dependencies..."
sudo apt-get update -qq
sudo apt-get install -y -qq software-properties-common > /dev/null
sudo add-apt-repository -y ppa:ubuntu-toolchain-r/test > /dev/null 2>&1
sudo add-apt-repository -y ppa:mhier/libboost-latest > /dev/null 2>&1

# LLVM
wget -qO- https://apt.llvm.org/llvm-snapshot.gpg.key | sudo tee /etc/apt/trusted.gpg.d/llvm.asc > /dev/null
echo "deb http://apt.llvm.org/$(lsb_release -cs)/ llvm-toolchain-$(lsb_release -cs)-19 main" | sudo tee /etc/apt/sources.list.d/llvm-19.list > /dev/null

sudo apt-get update -qq
DEBIAN_FRONTEND=noninteractive sudo apt-get install -y -qq \
    gcc-15 g++-15 cmake ninja-build pkg-config \
    libboost1.83-all-dev libarchive-dev libgmp-dev libcrypto++-dev libtbb-dev \
    libhugetlbfs-dev liburing-dev libzstd-dev libbrotli-dev libcap-dev libssl-dev \
    clang-19 llvm-19-dev curl ca-certificates git > /dev/null

# cmake upgrade
if ! cmake --version 2>/dev/null | grep -q "3\.2[7-9]\|3\.[3-9]"; then
    cd /tmp
    wget -q https://github.com/Kitware/CMake/releases/download/v3.31.4/cmake-3.31.4-linux-x86_64.tar.gz
    tar xzf cmake-3.31.4-linux-x86_64.tar.gz
    sudo cp -f cmake-3.31.4-linux-x86_64/bin/cmake /usr/local/bin/
    sudo cp -f cmake-3.31.4-linux-x86_64/bin/ctest /usr/local/bin/
    sudo cp -rf cmake-3.31.4-linux-x86_64/share/cmake-3.31 /usr/local/share/
    rm -rf cmake-3.31.4-linux-x86_64*
fi

# Rust
if ! command -v cargo &>/dev/null; then
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --default-toolchain 1.91.1 --profile minimal
    source $HOME/.cargo/env
fi

# HWE kernel
if [ "$(uname -r | cut -d. -f1)" -lt 6 ]; then
    echo "Upgrading kernel to 6.x for io_uring support..."
    DEBIAN_FRONTEND=noninteractive sudo apt-get install -y -qq linux-generic-hwe-22.04 > /dev/null
    echo "REBOOT REQUIRED: run 'sudo reboot' then re-run this script"
    exit 0
fi

echo ""
echo "======================================"
echo "  Dependencies installed!"
echo "  Next: clone Meritium repo and build"
echo "======================================"
echo ""
echo "  git clone https://github.com/meritium/meritium.git"
echo "  cd meritium"
echo "  # Build C++:"
echo "  cd monad-fork/monad && CC=gcc-15 CXX=g++-15 ./scripts/configure.sh && cmake --build build --target monad_execution monad monad-mpt -j\$(nproc)"
echo "  # Build Rust:"
echo "  cd ../monad-bft && TRIEDB_TARGET=triedb_driver CC=gcc-15 CXX=g++-15 cargo build --release -p monad-node -p monad-rpc"
echo ""
