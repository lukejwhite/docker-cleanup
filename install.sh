#!/usr/bin/env bash
# Symlink docker-cleanup into ~/.local/bin (no sudo required).
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/docker-cleanup"
dest_dir="${HOME}/.local/bin"
dest="${dest_dir}/docker-cleanup"

mkdir -p "$dest_dir"
ln -sf "$src" "$dest"
chmod +x "$src"
echo "linked $dest -> $src"

case ":${PATH}:" in
  *":${dest_dir}:"*)
    echo "ready: run 'docker-cleanup'"
    ;;
  *)
    echo
    echo "${dest_dir} is not on your PATH. Add this to ~/.zshrc:"
    echo "  export PATH=\"\$HOME/.local/bin:\$PATH\""
    ;;
esac
