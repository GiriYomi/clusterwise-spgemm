# 2026 年 4 月本地 OpenEvolve 实验

4 月 20 日至 21 日，Vlength 和 Hierarchical 各完成 70 轮。本页保留当时的逐矩阵结果和候选策略。仓库的运行说明见 [README_EVOLVE.md](README_EVOLVE.md)，最新一批实验见 [7 月 26 日分析](EVOLUTION_70_ANALYSIS.md)。

## 评分机制

```
combined_score = 0.80 × avg_timing_speedup_median + 0.20 × avg_clustering_score
```

- **timing (80%)**：`baseline_median_ms / candidate_median_ms`，1 次 warmup + 3 次计时取中位数
- **clustering (20%)**：`0.8 × min(baseline_clusters/cand_clusters, 2.0) + 0.2 × min(cand_max_cs/baseline_max_cs, 2.0)`，封顶 2.0 防刷分
- **slowdown penalty**：若 `avg_timing_speedup_median < 0.8`，`combined *= avg_speedup`
- baseline 得分为 1.0。总分同时受计时和聚类指标影响。

两个 config 的 prompt 里都写了 80/20，与代码常量 `_WEIGHT_TIMING=0.80` / `_WEIGHT_CLUSTERING=0.20` 一致。

**Stage-1 数据集**（实际只用这 5 个，`evaluate()` 硬编码只跑 stage1）：
`patents_main`, `webbase-1M`, `kkt_power`, `AS365`, `M6`

`NLR`、`GAP-road`、`europe_osm`、`com-LiveJournal` 在本批实验中未评测。[评测入口](evaluator.py#L690)中的 `evaluate_stage2()` 同样调用只跑 stage 1 的 `evaluate()`。

### Fingerprint 缓存

`fingerprint_cache.json` 按 (num_clusters, max_cs) across all matrices 做指纹。指纹命中则直接复用历史分数，跳过计时——用来消除计时噪声。**注意**：如果改了评分权重或数据集，这个缓存会返回旧权重下的分数，需要删掉重跑 baseline。

---

## 实验结果

### VlengthCluster — `evolve_runs/vlength_20260420_210803/`

**combined_score = 1.1346**（+13.5%），best 出现在 iteration 28 / generation 3

| 矩阵 | baseline ms | best ms | speedup | clusters |
|---|---|---|---|---|
| patents_main | 16.23 | 15.57 | 1.042 | 239k → 207k |
| webbase-1M | 50.25 | 35.67 | **1.409** | 248k → 164k |
| kkt_power | 206.16 | 199.76 | 1.032 | 2055k → 2052k |
| AS365 | 471.65 | 528.02 | 0.893 | 3799k → 1988k |
| M6 | 427.64 | 505.13 | 0.847 | 3502k → 1816k |

`avg_timing_speedup_median = 1.0445`, `avg_clustering_score = 1.4946`

**演化出的策略**（原始文件 `evolve_runs/vlength_20260420_210803/best/best_program.cpp`）：
把 Jaccard 换成 **overlap coefficient**（从 Jaccard 反推交集大小再除以 min degree），再叠四层启发式：
1. **degree-aware 阈值放松**：min-degree 越大放松越少（≥1024 放松 0.02，≥256 放松 0.06，≥64 放松 0.03）——高度数行谨慎合并防 cache thrash
2. **adjacency stitching**：与簇头不够像时，退而比较**前一行**（阈值再降 0.05，且要求 degree 比 ≤ 2.5）
3. **degree budget**：`max_cluster_size × 512`，限制簇内触及的 B-row 总量
4. **绝对交集 fallback**：即使比例不够，共享列数 ≥ max(2, 0.06×mindeg) 也合并

### Hierarchical — `evolve_runs/hierarchical_20260421_031627/`

**combined_score = 1.0281**（+2.8%），best 出现在 iteration 27 / generation 2

| 矩阵 | baseline ms | best ms | speedup | clusters |
|---|---|---|---|---|
| patents_main | 4.24 | 4.06 | 1.046 | — |
| webbase-1M | 63.69 | 59.07 | 1.078 | — |
| kkt_power | 180.73 | 172.06 | 1.050 | — |
| AS365 | 354.33 | 352.43 | 1.005 | 584k → 554k |
| M6 | 322.14 | 325.04 | 0.991 | 539k → 508k |

`avg_timing_speedup_median = 1.0342`, `avg_clustering_score = 1.0037`

**演化出的策略**（原始文件 `evolve_runs/hierarchical_20260421_031627/best/best_program.cpp`）：
骨架（priority queue + union-find）保持不变，唯一改动是把 `jaccard_similarity` 换成**列频率加权 Jaccard**：
- 预计算 `col_w[c]` = 引用列 c 的行数
- 相似度 = `Σ col_w[共享列] / (row_w[a] + row_w[b] - Σ col_w[共享列])`
- 直觉：共享**高频列**（对应被反复访问的 B-row）比共享冷门列更有 cache 价值

顺带修了个 bug：函数开头 `while(!sims.empty()) sims.pop()` 清空全局队列，避免跨次调用的陈旧状态。

---

## 当时的观察

**Vlength vs Hierarchical 的性质差异很明显：**

- Vlength 的 clustering score 冲到 1.49（AS365/M6 逼近 2.0 上限），但这两个矩阵反而**变慢了**（0.89x / 0.85x）。原因：连续性约束下，为了减少簇数把不太相似的行硬凑进一个簇，B-row 工作集反而变大。**80/20 权重下这仍然得了高分——评分函数可能被 clustering 项部分套利了。**
- Hierarchical 的 timing 各矩阵均衡（全部 ≈1.0），但 clustering 几乎没提升（1.0037）。baseline 的 union-find 已经做得不错，LLM 只能在相似度函数上做文章。

**可以试的方向：**

1. **Vlength 的 AS365/M6 回归**是最明显的短板。可以在 prompt 里加一句"不要为了减少簇数牺牲单矩阵性能"，或者把 clustering 权重降到 0.1。
2. **Hierarchical 空间没打开**：prompt 的 STRATEGIES 只写了"Use different similarity function"，LLM 果然只改了相似度。可以加入合并顺序、簇大小自适应、centroid-based merge 等方向。
3. **上全量 9 个矩阵**：现在只跑 5 个 stage1，`NLR`/`GAP-road`/`europe_osm`/`com-LiveJournal` 从没验证过。best program 在大矩阵上的表现是未知数。
4. **交叉验证**：把 vlength 的 overlap-coefficient 思路移植到 hierarchical，或反之（加权 Jaccard 用到 vlength）。

---

## 存档线索

4 月两次运行的本地存档包含 `best/`、`checkpoints/checkpoint_70/` 和 `logs/`。更早的运行位于 `evolve_runs/20260316_*` 和 `evolve_runs/20260317_*`，仓库保留了 3 月的 [Hierarchical](best_hierarchical/) 和 [Vlength](best_vlength/) 候选快照。

7 月 26 日部署记录指向 `dgx-spark:~/projects/clusterwise-spgemm`，同步前备份在该目录下的 `.pre_evolve_backup/`。当时的矩阵和 close-pairs 路径分别为 `~/datasets/spgemm/<name>/<name>.mtx` 和 `~/datasets/spgemm/reordering/close_pairs/<name>.mtx`。本地的计时和指纹缓存未同步。
