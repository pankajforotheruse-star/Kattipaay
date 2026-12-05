#!/usr/bin/env bash
# Download only the pinned Blender release from Blender's official hosts.
# Publish the archive only after checking against a valid official manifest.
set -euo pipefail
[[ $# -eq 1 ]] || { echo 'Usage: download_blender.sh DESTINATION' >&2; exit 2; }
mkdir -p -- "$1"
cd -- "$1"
archive=blender-5.3.0-linux-x64.tar.xz
manifest=blender-5.3.0.sha256
hosts=(https://download.blender.org/release/Blender5.3 https://mirror.blender.org/release/Blender5.3)
trap 'rm -f -- "$archive.part" "$manifest.part"' EXIT
rm -f -- "$archive" "$archive.part" "$manifest.part"

fetch() {
  local url="$1" destination="$2"
  rm -f -- "$destination"
  echo "Downloading official Blender asset: $url"
  if ! curl --fail --location --proto '=https' --proto-redir '=https' --retry 2 --retry-all-errors --retry-max-time 150 --connect-timeout 20 --max-time 180 "$url" -o "$destination"; then
    rm -f -- "$destination"
    echo "Official Blender asset unavailable: $url" >&2
    return 1
  fi
  test -s "$destination"
}

expected=''
for host in "${hosts[@]}"; do
  if fetch "$host/$manifest" "$manifest.part"; then
    expected=$(awk -v name="$archive" '$2==name || $2=="*" name { print $1 }' "$manifest.part")
    if [[ "$expected" =~ ^[[:xdigit:]]{64}$ ]]; then
      break
    fi
    expected=''
    echo "Missing, malformed or duplicate archive checksum in $host/$manifest" >&2
  fi
done
[[ -n "$expected" ]] || { echo '::error::No valid official Blender checksum'; exit 1; }
echo "Official Blender SHA256: $expected"

for host in "${hosts[@]}"; do
  if fetch "$host/$archive" "$archive.part"; then
    if printf '%s  %s\n' "$expected" "$archive.part" | sha256sum --check -; then
      mv -- "$archive.part" "$archive"
      echo 'BLENDER_DOWNLOAD: PASS verified pinned archive'
      exit 0
    fi
    echo "Checksum mismatch for $host/$archive; rejecting bytes" >&2
    rm -f -- "$archive.part"
  fi
done
echo '::error::No checksum-verified Blender archive available from official hosts'
exit 1
