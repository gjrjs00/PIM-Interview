#ifndef COMMON_H
#define COMMON_H

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

// PERF: per-root cycle counts; slows the run, so timing runs use -DNO_PERF.
#ifndef NO_PERF
#define PERF
#endif
#define NO_PARTITION_AS_POSSIBLE

#if defined(CLIQUE4) || defined(CLIQUE5)
#define BITMAP
#endif

#define DATA_DIR "./data/bin/"
#if defined(SELF)
#define DATA_NAME "self-defined"
#define N (1<<5)
#define M (1<<5)
#elif defined(WV)
#define DATA_NAME "Wiki-Vote"
#define N (1<<13)
#define M (1<<18)
#elif defined(PP)
#define DATA_NAME "p2p-Gnutella04"
#define N (1<<14)
#define M (1<<17)
#elif defined(CA)
#define DATA_NAME "CA-AstroPh"
#define N (1<<15)
#define M (1<<20)
#elif defined(YT)
#define DATA_NAME "com-youtube"
#define N (1<<21)
#define M (1<<23)
#elif defined(PT)
#define DATA_NAME "cit-Patents"
#define N (1<<22)
#define M (1<<26)
#elif defined(CJ)
#define DATA_NAME "com-LiveJournal"
#define N (1<<22)
#define M (1<<27)
#elif defined(LJ)
#define DATA_NAME "soc-LiveJournal"
#define N (1<<23)
#define M (1<<27)
#elif defined(WT)
#define DATA_NAME "WikiTalk"
#define N (1<<22)
#define M (1<<24)
#elif defined(PK)
// soc-Pokec: 1.63M vertices, 30.6M directed edges, low degree skew.
#define DATA_NAME "soc-Pokec"
#define N (1<<21)
#define M (1<<26)

#else
#warning "No graph selected, fall back to PP."
#define DATA_NAME "p2p-Gnutella04"
#define N (1<<14)
#define M (1<<17)
#endif
#define DATA_PATH DATA_DIR DATA_NAME ".bin"


#ifndef NR_DPUS
#warning "No NR_DPUS defined, fall back to 1."
#define NR_DPUS 1
#endif
#ifndef NR_TASKLETS
#warning "No NR_TASKLETS defined, fall back to 1."
#define NR_TASKLETS 1
#endif
#ifndef DPU_BINARY
#warning "No DPU_BINARY defined, fall back to bin/dpu."
#define DPU_BINARY "bin/dpu"
#endif
#ifndef DPU_ALLOC_BINARY
#warning "No DPU_ALLOC_BINARY defined, fall back to bin/dpu_alloc."
#define DPU_ALLOC_BINARY "bin/dpu_alloc"
#endif

#if defined(CLIQUE2)
#define KERNEL_FUNC clique2
#define PATTERN_NAME "clique2"
#elif defined(CLIQUE3)
#define KERNEL_FUNC clique3
#define PATTERN_NAME "clique3"
#elif defined(CLIQUE4)
#define KERNEL_FUNC clique4
#define PATTERN_NAME "clique4"
#elif defined(CLIQUE5)
#define KERNEL_FUNC clique5
#define PATTERN_NAME "clique5"
#elif defined(CYCLE4)
#define KERNEL_FUNC cycle4
#define PATTERN_NAME "cycle4"
#elif defined(HOUSE5)
#define KERNEL_FUNC house5
#define PATTERN_NAME "house5"
#elif defined(TRI_TRI6)
#define KERNEL_FUNC tri_tri6
#define PATTERN_NAME "tri_tri6"
#elif defined(QG3)
#define KERNEL_FUNC qg3
#define PATTERN_NAME "qg3"
#elif defined(PENTAGON)
#define KERNEL_FUNC pentagon
#define PATTERN_NAME "pentagon"
#elif defined(HOURGLASS)
#define KERNEL_FUNC hourglass
#define PATTERN_NAME "hourglass"
#elif defined(K4_TAIL5)
#define KERNEL_FUNC k4_tail5
#define PATTERN_NAME "k4_tail5"
#elif defined(P_P6)
#define KERNEL_FUNC p_p6
#define PATTERN_NAME "p_p6"
#elif defined(HOUSE5_X)
#define KERNEL_FUNC house5_x
#define PATTERN_NAME "house5_x"
#elif defined(HOUSE5_Y)
#define KERNEL_FUNC house5_y
#define PATTERN_NAME "house5_y"
#else
#warning "No kernel function selected, fall back to house5."
#define KERNEL_FUNC house5
#define PATTERN_NAME "house5"
#endif

#define node_t uint32_t
#define edge_ptr uint32_t
#define ans_t uint64_t
#define SIZE_NODE_T_LOG 2
#define SIZE_EDGE_PTR_LOG 2
#define INVALID_NODE ((node_t)(-1))
#define DPU_N ((1<<24)/sizeof(edge_ptr))
#define DPU_M ((1<<25)/sizeof(node_t))
#define DPU_ROOT_NUM ((1<<20)/sizeof(node_t))
#define BITMAP_SIZE 32  // 1024 bits
#define BUF_SIZE 32
// Entries per MRAM scratch buffer; the host exits if any vertex degree exceeds it.
#ifndef MRAM_BUF_SIZE
#define MRAM_BUF_SIZE 32768
#endif
// Degree thresholds: branch-level split on the DPU, heavy batches, and OFIS_HYBRID routing.
#ifndef BRANCH_LEVEL_THRESHOLD
#define BRANCH_LEVEL_THRESHOLD 16
#endif
#ifndef BATCH_HEAVY_THRESHOLD
#define BATCH_HEAVY_THRESHOLD 16
#endif
#ifndef GRAN_SPLIT_THRESHOLD
#define GRAN_SPLIT_THRESHOLD 16
#endif
#ifndef GRAN_RANK_THRESHOLD
#define GRAN_RANK_THRESHOLD 0
#endif
#define PARTITION_M ((1<<22)/sizeof(node_t))
#ifndef OFIS_NO_MODE
#define OFIS_MODE   // selective refill; -DOFIS_NO_MODE builds static PimPam
#endif
// Roots per refill batch (OFIS_MODE).
#ifndef OFIS_FIXED_BATCH
#define OFIS_FIXED_BATCH 16
#endif
// Host threads for CPU_COMPACTION (static PimPam builds each DPU's compact CSR on the host).
#ifndef CPU_COMPACTION_THREADS
#define CPU_COMPACTION_THREADS 32
#endif
// Dispatch granularity: OFIS_DPU (default) or OFIS_HYBRID.
#if !defined(OFIS_DPU) && !defined(OFIS_HYBRID)
#define OFIS_DPU
#endif
#ifndef OFIS_NO_THREAD_INIT_CSR_XFER
// Split the initial CSR transfer across worker threads (resident-graph path).
#define OFIS_THREAD_INIT_CSR_XFER
#endif

// Build rCSR payloads in producer threads ahead of dispatch (non-resident path).
#ifndef OFIS_NO_COMPACT_PIPELINE
#define OFIS_COMPACT_PIPELINE
#endif
// Twice NR_DPUS, so producers do not block on push.
#ifndef OFIS_COMPACT_PIPELINE_QUEUE_DEPTH
#define OFIS_COMPACT_PIPELINE_QUEUE_DEPTH (NR_DPUS * 2)
#endif
#ifndef OFIS_COMPACT_PIPELINE_PRODUCERS
#define OFIS_COMPACT_PIPELINE_PRODUCERS MAX_N_RANK
#endif

// OFIS_PREBUILD_ALL: OFIS-PimPam baseline; build every rCSR before dispatch, without overlap.
#if defined(OFIS_PREBUILD_ALL) && defined(OFIS_COMPACT_PIPELINE)
#error "OFIS_PREBUILD_ALL replaces the prefetch pipeline; build it with -DOFIS_NO_COMPACT_PIPELINE."
#endif
// Roots per batch in the bulk build.
#ifndef OFIS_PREBUILD_BATCH
#define OFIS_PREBUILD_BATCH 1
#endif
// Host threads for the bulk build.
#ifndef OFIS_PREBUILD_THREADS
#define OFIS_PREBUILD_THREADS 32
#endif
// Both build modes hand ready payloads to the workers.
#if defined(OFIS_COMPACT_PIPELINE) || defined(OFIS_PREBUILD_ALL)
#define OFIS_PAYLOAD_PATH
#endif

// Answer collection: after the run (default), when a DPU retires, or after every batch.
#if (defined(OFIS_COLLECT_AT_END) + defined(OFIS_COLLECT_ON_FINAL_RETIRE) + defined(OFIS_COLLECT_PER_BATCH)) > 1
#error "Choose only one OFIS answer collection mode."
#endif
#if !defined(OFIS_COLLECT_AT_END) && !defined(OFIS_COLLECT_ON_FINAL_RETIRE) && !defined(OFIS_COLLECT_PER_BATCH)
#define OFIS_COLLECT_AT_END
#endif

#define MAX_N_RANK (NR_DPUS/64)
#define MAX_N_THREAD MAX_N_RANK

#ifdef OFIS_HYBRID
#if !defined(OFIS_PAYLOAD_PATH)
#error "OFIS_HYBRID needs the non-resident payload path: OFIS_COMPACT_PIPELINE (default) or -DOFIS_PREBUILD_ALL -DOFIS_NO_COMPACT_PIPELINE."
#endif
#if defined(OFIS_NO_MODE)
#error "OFIS_HYBRID needs the DPU state loop (OFIS_MODE); do not build with -DOFIS_NO_MODE."
#endif
#endif

// Flags that refine another flag; fail instead of being silently ignored.
#if defined(BATCH_TIER_BY_COUNT) && !defined(BATCH_DEG_BUDGET)
#error "BATCH_TIER_BY_COUNT needs BATCH_DEG_BUDGET (a tier is the root count of a degree-budget batch). For hierarchy without batching use OFIS_HYBRID with -DGRAN_SPLIT_THRESHOLD/-DGRAN_RANK_THRESHOLD."
#endif
#if defined(TASKLET_IDLE) && !defined(PERF)
#error "TASKLET_IDLE needs PERF (idle cycles are stored in cycle_ct[]); drop -DNO_PERF."
#endif

typedef struct Graph {
    node_t n;  // number of vertices
    edge_ptr m;  // number of edges
    edge_ptr row_ptr[N];
    node_t col_idx[M];
    uint64_t root_num[NR_DPUS];  // number of search roots allocated to dpu
    node_t *roots[NR_DPUS];
} Graph;

#define ALIGN(x, a) (((x) + (a)-1) & ~((a)-1))
#define ALIGN2(x) ALIGN(x, 2)
#define ALIGN4(x) ALIGN(x, 4)
#define ALIGN8(x) ALIGN(x, 8)
#define ALIGN16(x) ALIGN(x, 16)
#define ALIGN_LOWER(x, a) ((x) & ~((a)-1))
#define ALIGN2_LOWER(x) ALIGN_LOWER(x, 2)
#define ALIGN4_LOWER(x) ALIGN_LOWER(x, 4)
#define ALIGN8_LOWER(x) ALIGN_LOWER(x, 8)
#define ALIGN16_LOWER(x) ALIGN_LOWER(x, 16)

#define MIN(a, b) ((a) < (b) ? (a) : (b))
#define MAX(a, b) ((a) > (b) ? (a) : (b))

#define ANSI_COLOR_RED     "\x1b[31m"
#define ANSI_COLOR_GREEN   "\x1b[32m"
#define ANSI_COLOR_RESET   "\x1b[0m"

#endif // COMMON_H
