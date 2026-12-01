#!/bin/bash
# Per-root degree and CPU matching time on PT for Figure 3. With -DDEGCYCLE_CPU the host matches
# the pattern from every root on the CPU (no DPU launch) and writes "node,degree,ns" per node.
# Output: result/degcpu_<pattern>_<DATA>.csv (DATA = long name, e.g. cit-Patents)
# Usage: CELLS="PT" PATTERNS="HOUSE5 P_P6" bash scripts/run/run_degcpu.sh
set -u
cd "$(cd "$(dirname "${BASH_SOURCE[0]}")/../../src" && pwd)"  # build and run in paper_artifacts/src
UPMEM_HOME="${UPMEM_HOME:?set UPMEM_HOME to your UPMEM SDK path}"
export PATH="$UPMEM_HOME/bin:$PATH"
COMMON="NR_DPUS=1024 NR_TASKLETS=16 PIPELINE_PRODUCERS=16"
CELLS=${CELLS:-"PT"}; PATTERNS=${PATTERNS:-"HOUSE5 P_P6"}
DEFS="-DDEGCYCLE_CPU -DOFIS_SCALAR_ANS -DNO_PERF -DOFIS_LEAN"
# DEGCYCLE_CPU runs on the CPU only, so no sudo or DPU allocation is needed
RUN="env LD_LIBRARY_PATH=$UPMEM_HOME/lib DC_THREADS=${DC_THREADS:-32} DC_REPS=${DC_REPS:-1} ./bin/host"
mkdir -p result

for P in $PATTERNS; do for G in $CELLS; do
  echo "================= degcpu  $G / $P ================="
  make clean >/dev/null 2>&1
  if ! make -j16 all GRAPH=$G PATTERN=$P $COMMON EXTRA_DEFS="$DEFS" >"${TMPDIR:-/tmp}/pimgrasp.$$.dcpu.build" 2>&1; then
    echo "  BUILD FAIL: $(tail -4 "${TMPDIR:-/tmp}/pimgrasp.$$.dcpu.build")"; continue; fi
  $RUN 2>&1 | grep -aiE 'DEGCYCLE_CPU|wrote'
  [ "${PIPESTATUS[0]}" = 0 ] || echo "  RUN FAIL: $G / $P"
done; done
echo "==== DONE ====  CSVs: src/result/degcpu_<pat>_<data>.csv (-> bundle result/ via symlink)"
