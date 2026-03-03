#!/usr/bin/env bash
set -euo pipefail

BIO_ENV="${BIO_ENV:-bio-tools}"

UNIQUE="pretrain_paperlike/work/unique.fa"
CLUSTER="pretrain_paperlike/out/linclust_cluster.tsv"
SIZE_STATS="pretrain_paperlike/work/cluster_size_stats.txt"

OUT_DIR="repro/manifests"
OUT_FILE="$OUT_DIR/pretrain_paperlike_summary.txt"
mkdir -p "$OUT_DIR"

[ -f "$UNIQUE" ]  || { echo "Missing $UNIQUE"; exit 1; }
[ -f "$CLUSTER" ] || { echo "Missing $CLUSTER"; exit 1; }

NSEQ=$(conda run -n "$BIO_ENV" seqkit stats -T "$UNIQUE" | awk 'NR==2{print $4}')
NASSIGN=$(wc -l < "$CLUSTER" | tr -d ' ')
NCLUST=$(awk -F'\t' '$1==$2{c++} END{print c+0}' "$CLUSTER")

KEPT_PCT=$(awk -v c="$NCLUST" -v n="$NSEQ" 'BEGIN{printf "%.2f", (c/n)*100}')
COLLAPSED_PCT=$(awk -v k="$KEPT_PCT" 'BEGIN{printf "%.2f", 100-k}')
AVG_SIZE=$(awk -v a="$NASSIGN" -v c="$NCLUST" 'BEGIN{printf "%.3f", a/c}')

{
  echo "================ RiNALMo Pretraining Prep (paper-like) ================"
  echo
  echo "[OK] unique.fa: $UNIQUE"
  echo "[OK] cluster.tsv: $CLUSTER"
  echo
  echo "-------------------------- Where we are -------------------------------"
  echo "After exact dedup (rmdup): ${NSEQ} sequences"
  echo "After linclust (reps/clusters): ${NCLUST} clusters"
  echo "Assignments in cluster.tsv: ${NASSIGN} rows (should match unique seqs)"
  echo
  echo "--------------------- How much got collapsed --------------------------"
  echo "Kept as representatives: ${KEPT_PCT}%"
  echo "Collapsed by clustering: ${COLLAPSED_PCT}%"
  echo "Average cluster size: ${AVG_SIZE} sequences/cluster"
  echo
  echo "--------------------- Cluster size distribution -----------------------"
  if [ -f "$SIZE_STATS" ]; then
    cat "$SIZE_STATS"
  else
    echo "(cluster_size_stats.txt not found; skip)"
  fi
  echo
  echo "======================================================================="
} > "$OUT_FILE"

echo "[DONE] wrote $OUT_FILE"
