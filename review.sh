#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

case "${1:-review}" in
    review)
        python3 - "$repo_dir" <<'PYTHON'
import json
import math
from pathlib import Path
import sys

repo = Path(sys.argv[1])
evaluator = repo / "evaluator.py"
compile(evaluator.read_text(encoding="utf-8"), str(evaluator), "exec")
print("March 2026 archive — 60% timing and 40% clustering")

for label, directory in (
    ("Hierarchical", "best_hierarchical"),
    ("Variable-length", "best_vlength"),
):
    archive = repo / directory
    source = (archive / "best_program.cpp").read_text(encoding="utf-8")
    if any(source.count(marker) != 1 for marker in ("EVOLVE-BLOCK-START", "EVOLVE-BLOCK-END")):
        raise SystemExit(f"{directory}: expected exactly one marked evolution block")

    record = json.loads((archive / "best_program_info.json").read_text(encoding="utf-8"))
    metrics = record["metrics"]
    timing = metrics["avg_timing_speedup_median"]
    clustering = metrics["avg_clustering_score"]
    score = metrics["combined_score"]
    if not math.isclose(0.6 * timing + 0.4 * clustering, score) or metrics["datasets_passed"] != 5:
        raise SystemExit(f"{directory}: archived score or matrix count failed verification")
    print(f"{label}: {score:.4f} at iteration {record['iteration']} "
          f"({timing:.4f} timing, {clustering:.4f} clustering)")

print("Verified archived score arithmetic, candidate markers, and evaluator syntax.")
print("Read README.md for the findings and EVOLUTION_70_ANALYSIS.md for the July audit.")
PYTHON
        ;;
    smoke)
        exec bash "$repo_dir/run.sh" test
        ;;
    evolve)
        config="$(realpath "${2:-"$repo_dir/config_hierarchical.yaml"}")"
        [[ -r "$config" ]] || { echo "Config file is unreadable: $config" >&2; exit 1; }
        command -v openevolve-run >/dev/null || {
            echo "Install OpenEvolve 0.2.16 in your active Python environment." >&2
            exit 1
        }
        : "${OPENAI_API_KEY:?Export OPENAI_API_KEY before starting evolution}"

        export DATA_PATH="$(realpath -m "${DATA_PATH:-"$repo_dir/data"}")"
        export CLOSE_PAIR_DATA_PATH="$(realpath -m "${CLOSE_PAIR_DATA_PATH:-"$DATA_PATH/close_pairs"}")"
        for matrix in patents_main webbase-1M kkt_power AS365 M6; do
            [[ -r "$DATA_PATH/$matrix/$matrix.mtx" ]] || {
                echo "Missing matrix: $DATA_PATH/$matrix/$matrix.mtx" >&2
                exit 1
            }
            [[ -r "$CLOSE_PAIR_DATA_PATH/${matrix}_closepairs.txt" || -r "$CLOSE_PAIR_DATA_PATH/$matrix.mtx" ]] || {
                echo "Missing close pairs for $matrix in $CLOSE_PAIR_DATA_PATH" >&2
                exit 1
            }
        done

        cd "$repo_dir"
        CC=gcc make rmat
        mkdir -p evolve_runs
        output="$(mktemp -d "evolve_runs/hierarchical_$(date -u +%Y%m%d_%H%M%S)_XXXXXX")"
        exec openevolve-run sample/HierarchicalClusterSpGEMM.cpp evaluator.py \
            --config "$config" --output "$output"
        ;;
    -h|--help)
        echo "Usage: bash review.sh [review | smoke | evolve [config.yaml]]"
        ;;
    *)
        echo "Usage: bash review.sh [review | smoke | evolve [config.yaml]]" >&2
        exit 2
        ;;
esac
