#!/bin/bash
# Execution-time breakdown of PimPam, OFIS-PimPam, and PIM-grasp (barrier hybrid) per graph,
# pattern, and DPU count; source of Figures 1, 8, 9, 10, 11 and the "with overlap" arm of Fig. 15.
# Output: result/breakdown_<stamp>/breakdown.csv, summary.log, and one log per run.
# Usage: CELLS="PT CJ LJ" PATTERNS="HOUSE5 K4_TAIL5" DPUS="1024" REPS=1 bash run_breakdown.sh
#        LOGDIR=<dir> APPEND_CSV=1 adds rows to <dir>/breakdown.csv instead of replacing it.
set -u

# build and run in paper_artifacts/src
cd "$(cd "$(dirname "${BASH_SOURCE[0]}")/../../src" && pwd)"
UPMEM_HOME="${UPMEM_HOME:?set UPMEM_HOME to your UPMEM SDK path}"
export PATH="$UPMEM_HOME/bin:$PATH"
CELLS=${CELLS:-"PT CJ LJ"}
PATTERNS=${PATTERNS:-"HOUSE5 K4_TAIL5"}     # heavy = HOUSE5, light = K4_TAIL5
DPUS=${DPUS:-"64 128 256 512 1024"}         # sweep DPU count (per-cell inner loop)
REPS=${REPS:-1}
ENGINES=${ENGINES:-"pimpam ofispimpam pimgrasp"}
want(){ case " $ENGINES " in *" $1 "*) return 0;; *) return 1;; esac; }

MK="NR_DPUS=1024 NR_TASKLETS=16 PIPELINE_PRODUCERS=16"
RUN="sudo stdbuf -oL -eL env LD_LIBRARY_PATH=$UPMEM_HOME/lib ./bin/host"

# engine flag sets
PIMPAM_FLAGS="-DOFIS_NO_MODE -DPIMPAM_COLLECT_PARALLEL -DOFIS_SCALAR_ANS -DNO_PERF -DOFIS_LEAN"
OFISPIMPAM_FLAGS="-DOFIS_NO_COMPACT_PIPELINE -DOFIS_PREBUILD_ALL -DOFIS_PREBUILD_BATCH=1 -DOFIS_FIXED_BATCH=1 \
-DOFIS_COLLECT_PER_BATCH -DOFIS_SCALAR_ANS -DNO_PERF -DOFIS_LEAN"
# PIM-grasp runs the barrier hybrid: its ph.* timers separate the DPU wait (exec) from mux
# control and staging (other), which early promotion does not report separately.
PIMGRASP_FLAGS="-DOFIS_HYBRID -DBATCH_TIER_BY_COUNT -DBATCH_DEG_BUDGET=256 \
-DGRAN_IG_BATCH_N=32 -DGRAN_RANK_BATCH_N=128 -DROOTS_PER_DPU=2048 \
-DOFIS_COLLECT_ON_FINAL_RETIRE -DOFIS_SCALAR_ANS -DNO_PERF -DOFIS_LEAN"

echo "Requesting sudo (DPU allocation requires root)..."; sudo -v || exit 1
# Refresh the sudo timestamp: a full run outlasts the sudo timeout and ./bin/host needs root.
( while true; do sudo -n true 2>/dev/null || exit; sleep 50; done ) & SUDO_KA=$!
trap 'kill "$SUDO_KA" 2>/dev/null' EXIT INT TERM
mkdir -p result
STAMP=$(date +%Y%m%d-%H%M%S)
LOGDIR="${LOGDIR:-result/breakdown_$STAMP}"; mkdir -p "$LOGDIR"
SUMMARY="$LOGDIR/summary.log"
if [ "${APPEND_CSV:-0}" = 1 ]; then exec > >(tee -a "$SUMMARY") 2>&1; else exec > >(tee "$SUMMARY") 2>&1; fi
CSV="$LOGDIR/breakdown.csv"
if [ "${APPEND_CSV:-0}" != 1 ] || [ ! -s "$CSV" ]; then
  echo "engine,graph,pattern,dpus,run,e2e_ms,prep_ms,comp_exposed_ms,xfer_ms,exec_ms,collect_ms,other_ms,hidden_build_ms,op_ms,ans,status,readsort_ms,task_ms" >"$CSV"
fi
echo "==> $LOGDIR   REPS=$REPS   numa_balancing=$(cat /proc/sys/kernel/numa_balancing 2>/dev/null)"

build(){ make clean >/dev/null 2>&1; make -j16 all GRAPH=$1 PATTERN=$2 $MK EXTRA_DEFS="$3" >"${TMPDIR:-/tmp}/pimgrasp.$$.bd.build" 2>&1 \
         || { echo "  BUILD FAIL: $(tail -4 "${TMPDIR:-/tmp}/pimgrasp.$$.bd.build")"; return 1; }; }

# metric helpers: grep the host's printf output
m1(){ grep -aoE "$1 Time \(ms\): [0-9.]+" "$2" | grep -oE '[0-9.]+' | head -1; }   # first
msum(){ grep -aoE "$1 Time \(ms\): [0-9.]+" "$2" | grep -oE '[0-9.]+' \
        | awk '{s+=$1} END{if(NR)printf "%.6f", s}'; }                             # sum (per-round)
e2e_of(){ grep -aoE 'End-to-end Time \(ms\): [0-9.]+' "$1" | grep -oE '[0-9.]+' | tail -1; }
ans_of(){ grep -aoE 'DPU ans: [0-9]+' "$1" | grep -oE '[0-9]+' | tail -1; }
prebuild_of(){ grep -aF "[OFIS] bulk prebuild" "$1" 2>/dev/null | grep -oP "resident,\s*\K[0-9.]+" | tail -1; }
buildsum_of(){ grep -aF "$1" "$2" 2>/dev/null | grep -oP "sum=\K[0-9.]+" | head -1; }   # summed over threads
# phsum FIELD LOG: sum of "FIELD=NUM" over the hybrid per-phase lines (ph.DPU/IG/RANK),
# which split each phase into build / xfer / wait / collect (also printed under OFIS_LEAN).
phsum(){ grep -aE '^  ph\.(DPU|IG|RANK)' "$2" 2>/dev/null | grep -oP "$1=\s*\K[0-9.]+" \
         | awk '{s+=$1} END{if(NR)printf "%.6f", s}'; }
# per-thread average (ms) of a stage in the OFIS stage bottleneck report,
# e.g. compact_xfer (subgraph transfer) or answer_collect (result transfer).
stage_of(){ grep -aE "^  $1 " "$2" 2>/dev/null | grep -oP 'avg=\s*\K[0-9.]+' | head -1; }
sub(){ awk -v a="${1:-0}" -v b="${2:-0}" 'BEGIN{printf "%.3f", a-b}'; }
status_of(){ if grep -qa "All fine" "$1"; then echo fine; elif grep -qa "DPU ans:" "$1"; then echo ok; else echo "?"; fi; }

# parse ENGINE LOG GRAPH PATTERN RUN: append one CSV row and print a summary line.
# Six segments per engine sum to E2E: prep, comp (subgraph generation), xfer (subgraph
# transfer), exec (DPU wait), coll (result transfer), other (mux control, staging, gaps).
# hidden = PIM-grasp producer build overlapped with execution; reported, not part of the sum.
parse(){
  local eng="$1" log="$2" g="$3" p="$4" r="$5"
  local e2e prep comp xfer exec coll other hidden op ans st
  e2e=$(e2e_of "$log"); ans=$(ans_of "$log"); st=$(status_of "$log")
  xfer=0; other=0; hidden=0; op=0
  case "$eng" in
    pimpam)   # static path; the host residual (mux control, staging) is folded into prep
      comp=$(msum "Total Compacting" "$log");   comp="${comp:-0}"              # summed over rounds
      xfer=$(msum "DPU data transfer" "$log");  xfer="${xfer:-0}"              # rCSR push
      exec=$(m1 "DPU" "$log");                  exec="${exec:-0}"              # DPU Time
      coll=$(m1 "Answer collecting" "$log");    coll="${coll:-0}"              # result transfer
      other=0
      prep=$(awk -v a="${e2e:-0}" -v c="$comp" -v xf="$xfer" -v x="$exec" -v k="$coll" \
             'BEGIN{printf "%.3f", a-c-xf-x-k}') ;;                            # read+sort+task-assign+staging
    ofispimpam) # bulk prebuild; exec = wait_finish stage, other = residual of the operation time
      op=$(m1 "OFIS operation" "$log");         op="${op:-0}"
      comp=$(prebuild_of "$log");               comp="${comp:-0}"             # bulk prebuild
      xfer=$(stage_of compact_xfer "$log");     xfer="${xfer:-0}"             # subgraph transfer
      coll=$(stage_of answer_collect "$log");   coll="${coll:-0}"             # result transfer
      exec=$(stage_of wait_finish "$log");      exec="${exec:-0}"             # DPU wait
      other=$(awk -v o="$op" -v c="$comp" -v x="$xfer" -v k="$coll" -v e="$exec" \
              'BEGIN{v=o-c-x-k-e; if(v<0)v=0; printf "%.3f", v}')             # mux/staging/gaps
      prep=$(sub "$e2e" "$op") ;;
    pimgrasp) # barrier hybrid; comp/xfer/coll are the build, subgraph transfer, and result
      # transfer left on the critical path, exec is the ph.* wait
      op=$(m1 "OFIS operation" "$log");   op="${op:-0}"
      comp=$(phsum build "$log");         comp="${comp:-0}"    # ph.* build   (exposed subgraph gen)
      xfer=$(phsum xfer "$log");          xfer="${xfer:-0}"    # ph.* xfer    (subgraph transfer)
      coll=$(phsum collect "$log");       coll="${coll:-0}"    # ph.* collect (result transfer)
      exec=$(phsum wait "$log");          exec="${exec:-0}"    # ph.* wait    (DPU wait)
      other=$(awk -v o="$op" -v c="$comp" -v x="$xfer" -v k="$coll" -v e="$exec" \
              'BEGIN{v=o-c-x-k-e; if(v<0)v=0; printf "%.3f", v}')  # mux control, staging, gaps
      hidden=$(buildsum_of "producer build (hit)" "$log"); hidden="${hidden:-0}"  # build hidden by overlap
      prep=$(sub "$e2e" "$op") ;;
  esac
  # read+sort and task assign on their own (PimPam's prep_ms also holds host staging);
  # task assign exists only in PimPam.
  local readsort task
  readsort=$(awk -v a="$(msum "Data reading" "$log")" -v b="$(msum "Data Sorting" "$log")" 'BEGIN{printf "%.3f", a+b}')
  task=$(msum "Task Assign" "$log"); task="${task:-0}"
  echo "$eng,$g,$p,${D:-1024},$r,${e2e:-},$prep,$comp,$xfer,$exec,$coll,$other,$hidden,$op,${ans:-},$st,$readsort,$task" >>"$CSV"
  printf "    %-9s e2e=%-8s prep=%-7s sg-gen=%-7s sg-xfer=%-6s exec=%-8s res-xfer=%-6s other=%-7s hidden=%-8s (%s)\n" \
    "$eng" "${e2e:-NA}" "$prep" "$comp" "$xfer" "$exec" "$coll" "$other" "$hidden" "$st"
}

for P in $PATTERNS; do for G in $CELLS; do
  echo; echo "########################  $G / $P  ########################"
  Dpat="-D${P}_DYNAMIC"
  for D in $DPUS; do
    MK="NR_DPUS=$D NR_TASKLETS=16 PIPELINE_PRODUCERS=16"   # NR_DPUS swept here
    echo "  ---------------- ${D} DPUs ----------------"
    for r in $(seq 1 "$REPS"); do
      if want pimpam;   then build "$G" "$P" "$PIMPAM_FLAGS"       && { L="$LOGDIR/pimpam_${G}_${P}_${D}_r${r}.log";   $RUN >"$L" 2>&1; parse pimpam   "$L" "$G" "$P" "$r"; }; fi
      if want ofispimpam; then build "$G" "$P" "$OFISPIMPAM_FLAGS" && { L="$LOGDIR/ofispimpam_${G}_${P}_${D}_r${r}.log"; $RUN >"$L" 2>&1; parse ofispimpam "$L" "$G" "$P" "$r"; }; fi
      if want pimgrasp; then build "$G" "$P" "$PIMGRASP_FLAGS $Dpat" && { L="$LOGDIR/pimgrasp_${G}_${P}_${D}_r${r}.log"; $RUN >"$L" 2>&1; parse pimgrasp "$L" "$G" "$P" "$r"; }; fi
    done
  done
  # answer agreement across engines and DPU counts for this cell (ans = field 15)
  awk -F, -v g="$G" -v p="$P" 'NR>1 && $2==g && $3==p && $15!="" {u[$15]=1; last=$15}
    END{n=0; for(k in u)n++; if(n==0)print "  -> no ans"; else if(n==1)printf("  -> ANS MATCH: %s\n",last); else printf("  -> ** MISMATCH ** (%d distinct)\n",n)}' "$CSV"
done; done

echo; echo "======================================  BREAKDOWN CSV  ======================================"
column -s, -t "$CSV"
echo
echo "CSV: $CSV"
echo "segments (sum to E2E):"
echo "  PimPam    : prep(read+sort+task-assign) + comp + xfer + exec + collect"
echo "  OFIS-PimPam / PIM-grasp: prep(read+sort) + comp + xfer + exec + collect + other"
echo "hidden_build = producer build overlapped with execution (not in the sum; PIM-grasp only)."
