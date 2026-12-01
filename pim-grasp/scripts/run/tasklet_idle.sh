#!/bin/bash
# Intra-DPU tasklet idle time of PIM-grasp with on-demand task assignment off (static) and on
# (-D<PAT>_DYNAMIC), for Figure 13 (tasklet_idle). Idle of a work unit = sum over tasklets of
# (max tasklet cycles - own cycles). Output: result/lb/idle_<PAT>_<G>_{off,on}.dpuk + a summary.
# Usage: CELLS="CJ LJ" PATTERN=HOUSE5 bash scripts/run/tasklet_idle.sh
set -u
cd "$(cd "$(dirname "${BASH_SOURCE[0]}")/../../src" && pwd)"  # build and run in paper_artifacts/src
UPMEM_HOME=${UPMEM_HOME:?set UPMEM_HOME to your UPMEM SDK path}
export PATH=$UPMEM_HOME/bin:$PATH
COMMON="NR_DPUS=1024 NR_TASKLETS=16 PIPELINE_PRODUCERS=16"
CELLS=${CELLS:-"PT CJ PK LJ"}; PATTERN=${PATTERN:-HOUSE5}
# PIM-grasp (barrier hybrid, as in exp_ondemand_perdpu.sh) with -DPERF. -DTASKLET_IDLE makes
# cycle_ct hold the idle of each work unit (heavy root or light batch), summed per DPU in the
# DPUK dump.
BASE="-DOFIS_HYBRID -DBATCH_TIER_BY_COUNT -DBATCH_DEG_BUDGET=256 \
-DGRAN_IG_BATCH_N=32 -DGRAN_RANK_BATCH_N=128 -DROOTS_PER_DPU=2048 \
-DOFIS_COLLECT_ON_FINAL_RETIRE -DOFIS_SCALAR_ANS -DPERF -DOFIS_LEAN -DTASKLET_IDLE"
DYN="-D${PATTERN}_DYNAMIC"   # intra-DPU on-demand tasklet stealing ON
RUN="sudo stdbuf -oL env LD_LIBRARY_PATH=$UPMEM_HOME/lib ./bin/host"
CLK=350000000.0

echo "Requesting sudo (DPU allocation requires root)..."; sudo -v || exit 1
( while :; do sudo -n true 2>/dev/null || exit; sleep 50; done ) & KA=$!
trap 'kill "$KA" 2>/dev/null' EXIT INT TERM
mkdir -p result/lb

# sum of per-DPU idle cycles in a DPUK dump (field 3), in seconds
idlesum(){ awk '/^DPUK /{s+=$3} END{printf "%.6f", s/'"$CLK"'}' "$1"; }

run_variant(){ local G=$1 tag=$2 defs=$3
  make clean >/dev/null 2>&1
  make -j16 all GRAPH=$G PATTERN=$PATTERN $COMMON EXTRA_DEFS="$defs" >${TMPDIR:-/tmp}/pimgrasp.$$.idle.build 2>&1 \
    || { echo "  BUILD FAIL $G/$tag: $(tail -3 ${TMPDIR:-/tmp}/pimgrasp.$$.idle.build)"; return 1; }
  local dst="result/lb/idle_${PATTERN}_${G}_${tag}.dpuk"
  $RUN 2>&1 | tee ${TMPDIR:-/tmp}/pimgrasp.$$.idle_${G}_${tag}.log | grep -a '^DPUK ' > "$dst"
  local n; n=$(wc -l < "$dst")
  [ "$n" -ge 1 ] || { echo "  WARNING: no DPU kernel-time samples (check PERF build)"; return 1; }
  local ans; ans=$(grep -aoE 'DPU ans: [0-9]+' ${TMPDIR:-/tmp}/pimgrasp.$$.idle_${G}_${tag}.log | grep -oE '[0-9]+' | tail -1)
  printf "  [%s] idle=%ss rows=%s ans=%s -> %s\n" "$tag" "$(idlesum "$dst")" "$n" "${ans:-?}" "$dst"
}

echo "graph  idle_OFF(s)  idle_ON(s)  reduction%"
for G in $CELLS; do
  echo "================= $G / $PATTERN ================="
  run_variant "$G" off "$BASE"        || continue
  run_variant "$G" on  "$BASE $DYN"   || continue
  off=$(idlesum "result/lb/idle_${PATTERN}_${G}_off.dpuk")
  on=$(idlesum  "result/lb/idle_${PATTERN}_${G}_on.dpuk")
  awk -v g="$G" -v o="$off" -v n="$on" 'BEGIN{printf "%-6s %11.2f %11.2f %9.1f%%\n", g, o, n, (o>0?100*(o-n)/o:0)}'
done
echo "==== DONE ===="
