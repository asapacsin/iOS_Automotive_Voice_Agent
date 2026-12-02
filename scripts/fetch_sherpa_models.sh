#!/usr/bin/env bash
# Downloads the bundled sherpa-onnx models (F-05a §12 ASR, F-08 §14 KWS, F-04b speaker lock) from pinned Hugging Face
# revisions, verifies them against scripts/sherpa/models.sha256 and installs them as <dest>/{asr,kws,speaker} with a
# manifest each.
# Usage: scripts/fetch_sherpa_models.sh [dest]   (default App/NovaDrive/SherpaModels)
# Env: SHERPA_SHA_FILE overrides the checksum file (used by scripts/sherpa/test_checksum_failure.sh).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
dest="${1:-$root/App/NovaDrive/SherpaModels}"
sha_file="${SHERPA_SHA_FILE:-$root/scripts/sherpa/models.sha256}"
hf="https://huggingface.co"
# SHA-256 of a file on Linux (GNU sha256sum) and macOS (shasum; the Codemagic Mac's BSD sha256sum has no --check
# --strict --quiet, found 2026-12-02).
hash_of() {
  if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1"; else sha256sum "$1"; fi | awk '{print $1}'
}

# ASR: streaming zipformer small CTC zh int8, 2025-04-01 (Apache-2.0).
asr_repo="csukuangfj/sherpa-onnx-streaming-zipformer-small-ctc-zh-int8-2025-04-01"
asr_rev="a5f60fe00dcfbaf68fcc1c6b5cf53061e144d6da"
# KWS: wenetspeech 3.3M 2024-01-01 (Apache-2.0); the onnx files are byte-identical to the official
# k2-fsa kws-models release (same sha256), mirrored on HF because github.com release assets are not reachable.
kws_repo="Jeryuk/kws-zipformer-wenetspeech-3.3M-MNN"
kws_rev="df5d5e80a73b139d19217c46a9c72b6508c98b37"
kws_dir="kws-zipformer-wenetspeech-3.3M-MNN"
kws_enc="encoder-epoch-12-avg-2-chunk-16-left-64.onnx"
kws_dec="decoder-epoch-12-avg-2-chunk-16-left-64.onnx"
kws_join="joiner-epoch-12-avg-2-chunk-16-left-64.onnx"
# F-26 §5 items 6-7 (T-095a/d): the English models, loaded only in English mode.
# ASR en: streaming zipformer en 20M 2023-02-17, int8 transducer (Apache-2.0).
asr_en_repo="csukuangfj/sherpa-onnx-streaming-zipformer-en-20M-2023-02-17"
asr_en_rev="d42f2d9f7ca24806fb667456a18a9f1b60f70d16"
# KWS en: gigaspeech 3.3M 2024-01-01 (Apache-2.0, README "license: Apache License 2.0"), from the official k2-fsa
# kws-models release (no pinned Hugging Face copy); the tarball's SHA-256 is checked before it is unpacked.
kws_en_url="https://github.com/k2-fsa/sherpa-onnx/releases/download/kws-models/sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01.tar.bz2"
kws_en_tar_sha="f170013b4716e41b62b9bfd809687c207cef798ef9bc6534d524e17af9b6561a"
kws_en_dir="sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01"
# Speaker (F-04b): 3D-Speaker CAM++ zh/en 16k common advanced, exported to onnx by sherpa-onnx (about 28 MB).
# Licence: Apache-2.0 per the primary ModelScope card iic/speech_campplus_sv_zh_en_16k-common_advanced
# ("license: Apache License 2.0", checked 2026-11-05).
spk_repo="csukuangfj/speaker-embedding-models"
spk_rev="0743f301363dec56491a490f6d6cbc9d67f9a3bf"
spk_name="3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced"
spk_model="$spk_name.onnx"

[ -f "$sha_file" ] || { echo "fetch_sherpa_models: checksum file not found: $sha_file" >&2; exit 1; }
staging="$(mktemp -d "${TMPDIR:-/tmp}/sherpa-models.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
mkdir -p "$staging/asr" "$staging/kws" "$staging/speaker" "$staging/asr-en" "$staging/kws-en"

fetch() { # url out
  echo "fetch: $1"
  curl --fail --location --retry 3 --silent --show-error --output "$2" "$1"
}
fetch "$hf/$asr_repo/resolve/$asr_rev/model.int8.onnx" "$staging/asr/model.int8.onnx"
fetch "$hf/$asr_repo/resolve/$asr_rev/tokens.txt" "$staging/asr/tokens.txt"
for f in "$kws_enc" "$kws_dec" "$kws_join" tokens.txt; do
  fetch "$hf/$kws_repo/resolve/$kws_rev/$kws_dir/$f" "$staging/kws/$f"
done
fetch "$hf/$spk_repo/resolve/$spk_rev/$spk_model" "$staging/speaker/$spk_model"
for f in encoder-epoch-99-avg-1.int8.onnx decoder-epoch-99-avg-1.int8.onnx joiner-epoch-99-avg-1.int8.onnx tokens.txt; do
  fetch "$hf/$asr_en_repo/resolve/$asr_en_rev/$f" "$staging/asr-en/$f"
done
fetch "$kws_en_url" "$staging/kws-en.tar.bz2"
[ "$(hash_of "$staging/kws-en.tar.bz2")" = "$kws_en_tar_sha" ] \
  || { echo "fetch_sherpa_models: CHECKSUM MISMATCH for the English KWS tarball; nothing installed" >&2; exit 1; }
tar -xjf "$staging/kws-en.tar.bz2" -C "$staging"
for f in "$kws_enc" "$kws_dec" "$kws_join" tokens.txt; do
  cp "$staging/$kws_en_dir/$f" "$staging/kws-en/$f"
done
rm -rf "$staging/$kws_en_dir" "$staging/kws-en.tar.bz2"

# Every downloaded file must be listed, and every listed file must match.
listed="$(awk '{print $2}' "$sha_file" | sort)"
present="$(cd "$staging" && find asr kws speaker asr-en kws-en -type f | sort)"
if [ "$listed" != "$present" ]; then
  echo "fetch_sherpa_models: $sha_file does not list exactly the downloaded files" >&2
  diff <(echo "$listed") <(echo "$present") >&2 || true
  exit 1
fi
bad=0
while read -r want file; do
  [ -n "$file" ] || continue
  [ "$(hash_of "$staging/$file")" = "$want" ] || { echo "mismatch: $file" >&2; bad=1; }
done < "$sha_file"
if [ "$bad" != 0 ]; then
  echo "fetch_sherpa_models: CHECKSUM MISMATCH against $sha_file; nothing installed" >&2
  exit 1
fi

cat > "$staging/asr/asr.json" <<JSON
{"name": "zipformer-small-ctc-zh-int8-2025-04-01", "type": "ctc", "model": "model.int8.onnx", "tokens": "tokens.txt"}
JSON
cat > "$staging/kws/kws.json" <<JSON
{"name": "kws-zipformer-wenetspeech-3.3M-2024-01-01", "type": "transducer", "encoder": "$kws_enc", "decoder": "$kws_dec", "joiner": "$kws_join", "tokens": "tokens.txt"}
JSON
cat > "$staging/asr-en/asr.json" <<JSON
{"name": "streaming-zipformer-en-20M-2023-02-17-int8", "type": "transducer", "encoder": "encoder-epoch-99-avg-1.int8.onnx", "decoder": "decoder-epoch-99-avg-1.int8.onnx", "joiner": "joiner-epoch-99-avg-1.int8.onnx", "tokens": "tokens.txt"}
JSON
cat > "$staging/kws-en/kws.json" <<JSON
{"name": "kws-zipformer-gigaspeech-3.3M-2024-01-01", "type": "transducer", "encoder": "$kws_enc", "decoder": "$kws_dec", "joiner": "$kws_join", "tokens": "tokens.txt"}
JSON
cat > "$staging/speaker/speaker.json" <<JSON
{"name": "$spk_name", "model": "$spk_model"}
JSON

mkdir -p "$dest"
rm -rf "$dest/asr" "$dest/kws" "$dest/speaker" "$dest/asr-en" "$dest/kws-en"
cp -R "$staging/asr" "$staging/kws" "$staging/speaker" "$staging/asr-en" "$staging/kws-en" "$dest/"
echo "installed into $dest ($(du -sm "$dest" | cut -f1) MB)"
