#!/usr/bin/env bash
set -euo pipefail

SWAP_SIZE="${SWAP_SIZE:-8G}"

echo "==> 1. Enabling live zswap (zstd, 25% pool)..."
echo zstd | sudo tee /sys/module/zswap/parameters/compressor >/dev/null
echo 25   | sudo tee /sys/module/zswap/parameters/max_pool_percent >/dev/null
echo 1    | sudo tee /sys/module/zswap/parameters/enabled >/dev/null

echo "==> 2. Persisting zswap in GRUB..."
if ! grep -q 'zswap.enabled=1' /etc/default/grub; then
  sudo cp /etc/default/grub /etc/default/grub.bak
  sudo sed -i 's/^\(GRUB_CMDLINE_LINUX_DEFAULT="[^"]*\)"/\1 zswap.enabled=1 zswap.compressor=zstd zswap.max_pool_percent=25"/' /etc/default/grub
  sudo update-grub
fi

echo "==> 3. Configuring ${SWAP_SIZE} swap file (/swap.img)..."
if [ ! -f /swap.img ]; then
  sudo fallocate -l "$SWAP_SIZE" /swap.img
  sudo chmod 600 /swap.img
  sudo mkswap /swap.img
  sudo swapon /swap.img
fi
grep -q '^/swap.img ' /etc/fstab || echo '/swap.img none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null

echo "==> 4. Applying sysctl memory, I/O, and file-watcher tuning..."
sudo rm -f /etc/sysctl.d/99-swappiness.conf /etc/sysctl.d/99-zswap-opt.conf
cat << 'EOF' | sudo tee /etc/sysctl.d/99-agentic-lowram.conf >/dev/null
vm.swappiness=100
vm.vfs_cache_pressure=50
vm.page-cluster=0
vm.dirty_background_ratio=5
vm.dirty_ratio=10
vm.min_free_kbytes=131072
fs.inotify.max_user_watches=524288
fs.inotify.max_user_instances=1024
fs.file-max=2097152
EOF
sudo sysctl --system >/dev/null

echo "==> 5. Installing and configuring earlyoom..."
sudo apt-get update -qq && sudo apt-get install -y -qq earlyoom
sudo systemctl disable --now systemd-oomd 2>/dev/null || true

cat << 'EOF' | sudo tee /etc/default/earlyoom >/dev/null
EARLYOOM_ARGS="-r 60 -m 5 -s 10 --avoid '(^|/)(init|systemd|sshd|herdr|zsh|bash|tmux|caddy)$' --prefer '(^|/)(chrome|node-MainThread|claude|node|bun|python3|rustc|tsc)$'"
EOF
sudo systemctl enable --now earlyoom
sudo systemctl restart earlyoom

echo "==> 6. Disabling unused background daemons..."
sudo systemctl disable --now cups cups-browsed ModemManager bluetooth 2>/dev/null || true

echo "==> Done! All optimizations are active and persistent."
