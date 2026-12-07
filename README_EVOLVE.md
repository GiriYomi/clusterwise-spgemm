# OpenEvolve for Cluster-wise SpGEMM

This branch uses [OpenEvolve](https://github.com/codelion/openevolve) to optimize
the row clustering step in [Cluster-wise SpGEMM](README.md). Each candidate
rewrites a marked C++ block. The evaluator compiles the candidate and benchmarks
sparse matrix squaring on five SuiteSparse matrices.

## Experiment history

| Batch | Evidence |
| --- | --- |
| July 26, 2026 | [Full analysis](EVOLUTION_70_ANALYSIS.md) of `hierarchical_20260726_163816` and `vlength_20260726_061744`, added at `a42c6be`. The timing-only evaluator, manifests, and checkpoints were recorded in the machine-local runs. |
| April 20–21, 2026 | [Local run report](HANDOFF.md) for `hierarchical_20260421_031627` and `vlength_20260420_210803`, committed at `26a4c3a`. It records peak combined scores of 1.0281 and 1.1346 under the 80/20 protocol. The original run outputs were machine-local. |
| March 17, 2026 | [Hierarchical candidate and metrics](best_hierarchical/) and [Variable-length candidate and metrics](best_vlength/) at `55d4593`. The archived 60% timing and 40% clustering scores were 1.0930 at iteration 49 and 1.3884 at iteration 25. Both records show fingerprint-cache hits. |

### July results

The two runs each attempted 70 iterations on ten Cortex-X925 cores.

| Experiment | What the run established |
| --- | --- |
| Hierarchical | 16 of 70 candidates passed the source-boundary checks and received a performance score. The best overlap/balance candidate family averaged a combined score of 1.00382 over five measurements (95% confidence interval 0.9985–1.0092). Preprocessing was 2.4% to 14.4% faster across the five training matrices. |
| Variable-length | The top single score was 1.0253. The same code averaged 0.9928 over 23 measurements. |

Stable speedups remain unconfirmed. The analysis calls for independent
repeats, a Hierarchical rerun that prevents rejected candidates from becoming
parents, and a final evaluation on held-out matrices.

## Code

| Experiment | Seed | Config |
| --- | --- | --- |
| Hierarchical, with precomputed similar row pairs | [HierarchicalClusterSpGEMM.cpp](sample/HierarchicalClusterSpGEMM.cpp) | [config_hierarchical.yaml](config_hierarchical.yaml) |
| Variable-length, with consecutive rows in each cluster | [VlengthClusterSpGEMM.cpp](sample/VlengthClusterSpGEMM.cpp) | [config_vlength.yaml](config_vlength.yaml) |

Commit `26a4c3a` introduced the tracked [evaluator](evaluator.py), configs, and
seed markers. It scores the same five training matrices with 80% median-timing
speedup and 20% clustering score. Its fingerprint cache uses cluster counts and
maximum cluster sizes, so two different row assignments can reuse one score.
The July analysis uses a timing-only score.

The handoff fixes a clustered output writer that dropped values from multi-row
clusters. The smoke test checks the corrected output against row-wise SpGEMM
on two clusters whose rows are interleaved. Future timing runs use a fresh
cache namespace to measure the corrected kernel. The archived results describe
their original run versions.

## Run the checked-in experiment

Use Linux or WSL with GCC/G++ (C++17 and OpenMP), GNU Make, TBB development
libraries, and `python3 -m pip install openevolve==0.2.16` in an active
Python environment. On Ubuntu, the compiler and TBB packages are
`build-essential` and `libtbb-dev`. Set `OPENAI_API_KEY` in your
environment before starting a model run.

Place each matrix under `<DATA_PATH>/<name>/<name>.mtx` for `patents_main`,
`webbase-1M`, `kkt_power`, `AS365`, and `M6`. Hierarchical clustering
also needs each matrix's close-pairs file, named `<name>_closepairs.txt`
or `<name>.mtx` in the close-pairs directory.

| Environment variable | Default |
| --- | --- |
| `DATA_PATH` | `data/` in this checkout |
| `CLOSE_PAIR_DATA_PATH` | `<DATA_PATH>/close_pairs/` |
| `TBB_PREFIX` | System TBB |
| `OMP_NUM_THREADS` | Host CPU count |

The input files are separate from this source checkout. To populate the default
layout, use `bash run.sh build`, `bash run.sh download`, and
`bash run.sh gen-pairs-all`. The download command fetches all nine
paper matrices. With existing matrices, generate one pairs file with
`bash run.sh gen-pairs <name>`. The generator writes `<name>.mtx` in the
close-pairs directory.

Edit [config_hierarchical.yaml](config_hierarchical.yaml) to set the models,
iteration budget, and checkpoint interval. The launcher builds the GTgraph
objects and starts the checked-in 80/20 experiment in a new output directory.

```bash
bash review.sh evolve
# Or pass a separate Hierarchical configuration file.
bash review.sh evolve path/to/hierarchical-config.yaml
```

For a key-free assessment of the March Hierarchical candidate on those same
five matrices, build the dependencies and run the current evaluator directly.
The score will use the 80/20 protocol.

```bash
CC=gcc make rmat
python3 evaluator.py best_hierarchical/best_program.cpp
```

Keep the `EVOLVE-BLOCK-START` and `EVOLVE-BLOCK-END` marker lines intact.
Each output directory contains `best/`, `checkpoints/`, and `logs/`.
To resume, run `openevolve-run` with the chosen seed, `evaluator.py`,
`--config`, the original `--output`, and
`--checkpoint evolve_runs/<run>/checkpoints/checkpoint_<N>`. The run
outputs and the machine-local timing and fingerprint caches are git-ignored.
Use a fresh checkout or move the cache files aside when replacing input data.
