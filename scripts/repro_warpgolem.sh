#!/usr/bin/env bash
set -euo pipefail

# --------- CONFIG (اگه مسیرها فرق دارن فقط این بالا رو تغییر بده) ----------
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DATA_ROOT="${DATA_ROOT:-$PROJECT_ROOT/data}"                 # مسیر دیتاهای استخراج‌شده
DOWNLOADS_DIR="${DOWNLOADS_DIR:-$PROJECT_ROOT/downloads}"    # فایل‌های دانلودی (tar.gz و ...)
OUT_ROOT="${OUT_ROOT:-$PROJECT_ROOT/outputs}"               # خروجی‌ها
REPRO_DIR="${REPRO_DIR:-$PROJECT_ROOT/repro}"               # لاگ/مانیفست
BIO_ENV="${BIO_ENV:-bio-tools}"                             # env ابزارها (mmseqs/seqkit)
RINALMO_ENV="${RINALMO_ENV:-rinalmo}"                       # env اصلی

mkdir -p "$DATA_ROOT" "$DOWNLOADS_DIR" "$OUT_ROOT" "$REPRO_DIR/logs" "$REPRO_DIR/manifests"

# --------- SNAPSHOT (برای اینکه بعداً دقیق بدونیم چی بوده) ----------
{
  echo "## DATE: $(date -Is)"
  echo "## HOST: $(hostname)"
  echo "## PWD: $PROJECT_ROOT"
  echo
  echo "## GIT:"
  git rev-parse HEAD || true
  git status -sb || true
  echo
  echo "## DISK:"
  df -h || true
  echo
  echo "## GPU:"
  nvidia-smi || true
} | tee "$REPRO_DIR/logs/snapshot.txt"

# --------- IMPORTANT: CUDA_VISIBLE_DEVICES ----------
# قبلاً یک بار همین متغیر باعث شد GPU دیده نشه؛ اینجا صراحتاً تنظیمش می‌کنیم:
unset CUDA_VISIBLE_DEVICES

# --------- (اختیاری) مانيفست دانلودها + checksum ----------
# (این رو تو git می‌ذاریم، خود فایل‌ها رو نه)
if [ -d "$DOWNLOADS_DIR" ]; then
  find "$DOWNLOADS_DIR" -maxdepth 1 -type f -printf "%f\t%k KB\n" | sort \
    | tee "$REPRO_DIR/manifests/downloads_files.tsv" >/dev/null

  # اگر فایل‌ها خیلی بزرگن و وقت می‌گیره، این قسمت رو کامنت کن
  (cd "$DOWNLOADS_DIR" && sha256sum * 2>/dev/null | sort) \
    | tee "$REPRO_DIR/manifests/downloads_sha256.txt" >/dev/null || true
fi

# --------- PAPER-LIKE PRETRAIN PREPROCESS (کوچیک/دمویی یا واقعی) ----------
# مطابق مقاله: len filter (16..8192) + rmdup + linclust + LMDB :contentReference[oaicite:1]{index=1}
# اینجا فقط اسکلت می‌ذارم؛ مسیرها رو با فایل‌های واقعی خودت ست کن.

# مثال ورودی: یک fasta ادغام‌شده (RNAcentral + Rfam + ...)، فرضاً:
#   $DATA_ROOT/raw_corpus.fasta
RAW_FASTA="${RAW_FASTA:-$DATA_ROOT/raw_corpus.fasta}"
WORKDIR="${WORKDIR:-$PROJECT_ROOT/pretrain_paperlike/work}"
mkdir -p "$WORKDIR"

if [ -f "$RAW_FASTA" ]; then
  echo "[PREPROCESS] RAW_FASTA=$RAW_FASTA" | tee "$REPRO_DIR/logs/preprocess.txt"

  # 1) length filter + U->T (اگر قبلاً انجام دادی، این مرحله رو skip کن)
  # NOTE: دقیق‌ترین پیاده‌سازی بسته به ابزار/اسکریپت شماست.
  FILTERED_FASTA="$WORKDIR/corpus_len_16_8192.fasta"
  conda run -n "$BIO_ENV" bash -lc "
    seqkit seq -m 16 -M 8192 '$RAW_FASTA' \
    | seqkit replace -p U -r T \
    > '$FILTERED_FASTA'
  " |& tee "$REPRO_DIR/logs/01_filter_len_u2t.log"

  # 2) remove exact duplicates
  DEDUP_FASTA="$WORKDIR/corpus_dedup.fasta"
  conda run -n "$BIO_ENV" bash -lc "
    seqkit rmdup -s '$FILTERED_FASTA' > '$DEDUP_FASTA'
  " |& tee "$REPRO_DIR/logs/02_rmdup.log"

  # 3) clustering (mmseqs easy-linclust --min-seq-id 0.7 -c 0.8) :contentReference[oaicite:2]{index=2}
  CLUST_DIR="$WORKDIR/mmseqs_linclust_0p7_0p8"
  mkdir -p "$CLUST_DIR"
  conda run -n "$BIO_ENV" bash -lc "
    mmseqs easy-linclust '$DEDUP_FASTA' '$CLUST_DIR/clustered' '$CLUST_DIR/tmp' \
      --min-seq-id 0.7 -c 0.8
  " |& tee "$REPRO_DIR/logs/03_mmsq_linclust.log"

  # 4) (اینجا بسته به کد ریپو) ساخت LMDB
  # مثال فرضی (اسم/مسیر اسکریپت را با ریپو خودت هماهنگ کن):
  # conda run -n "$RINALMO_ENV" python scripts/build_lmdb.py --input ... --clusters ... --out ...
  echo "[PREPROCESS] TODO: LMDB build step (depends on repo script)" \
    | tee -a "$REPRO_DIR/logs/preprocess.txt"
else
  echo "[PREPROCESS] RAW_FASTA not found; skipping paper-like preprocess" \
    | tee "$REPRO_DIR/logs/preprocess.txt"
fi

# --------- DOWNSTREAM QUICK TESTS (همون‌هایی که قبلاً رفت) ----------
# اگر لازم داری دوباره ران بگیری:
# - splice: train_splice_site_prediction.py --prepare_data --test_only ...
# - mrl: train_ribosome_loading.py --prepare_data --test_only ...
# - ss: train_sec_struct_prediction.py --prepare_data --test_only ...
echo "[DONE] Script finished." | tee "$REPRO_DIR/logs/done.txt"

