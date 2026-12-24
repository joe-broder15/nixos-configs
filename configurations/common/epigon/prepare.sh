set -euo pipefail
umask 027
mkdir -p "$EPIGON_DIR"
cd "$EPIGON_DIR"

check_hash() {
  printf '%s  %s\n' "$1" "$2" | sha256sum --check --status
}

if [[ -e "$EPIGON_RELEASE" ]]; then
  if [[ -s "$EPIGON_RELEASE/model.gguf" && -s "$EPIGON_RELEASE/model.sha256" ]] &&
     (cd "$EPIGON_RELEASE" && sha256sum --check model.sha256) &&
     { [[ -z "$EPIGON_OUTPUT_SHA" ]] || check_hash "$EPIGON_OUTPUT_SHA" "$EPIGON_RELEASE/model.gguf"; }; then
    exit 0
  fi
  echo "Existing Epigon release failed verification. Move it aside before retrying: $EPIGON_RELEASE" >&2
  exit 1
fi

source="source-$EPIGON_REVISION.gguf"
partial="$source.partial"
remaining="$EPIGON_SOURCE_BYTES"
if [[ -f "$source" ]]; then
  check_hash "$EPIGON_SOURCE_SHA" "$source" || {
    echo "Cached Epigon source checksum mismatch; move $source aside before retrying." >&2
    exit 1
  }
  remaining=0
elif [[ -f "$partial" ]]; then
  have="$(stat -c %s "$partial")"
  if (( have > EPIGON_SOURCE_BYTES )); then
    echo "Partial source is too large; move $partial aside before retrying." >&2
    exit 1
  fi
  remaining=$((EPIGON_SOURCE_BYTES - have))
fi

available="$(df -B1 --output=avail . | tail -n 1 | tr -d ' ')"
if (( available < remaining + EPIGON_OUTPUT_RESERVE_BYTES )); then
  echo "Not enough free space for the remaining download and conversion output." >&2
  exit 1
fi

if [[ ! -f "$source" ]]; then
  if (( remaining > 0 )); then
    curl --fail --location --show-error --silent --continue-at - \
      --connect-timeout 20 --retry 4 --output "$partial" "$EPIGON_URL"
  fi
  check_hash "$EPIGON_SOURCE_SHA" "$partial" || {
    echo "Epigon source checksum mismatch; move $partial aside before retrying." >&2
    exit 1
  }
  mv -- "$partial" "$source"
fi

stage="$(mktemp -d .conversion.XXXXXXXX)"
trap 'rm -rf -- "$stage"' EXIT
"$EPIGON_QUANTIZER" --tensor-type-file "$EPIGON_TYPE_MAP" "$source" "$stage/model.gguf" MXFP4_MOE
python3 "$EPIGON_VERIFIER" "$source" "$stage/model.gguf" "$EPIGON_TYPE_MAP"
if [[ -n "$EPIGON_OUTPUT_SHA" ]]; then
  check_hash "$EPIGON_OUTPUT_SHA" "$stage/model.gguf"
fi
(cd "$stage" && sha256sum model.gguf > model.sha256)
mv -T -- "$stage" "$EPIGON_RELEASE"
cat "$EPIGON_RELEASE/model.sha256"
