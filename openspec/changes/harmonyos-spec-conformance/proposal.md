# 变更提案：鸿蒙实现与 Android 基线规格一致性矩阵（SDD）

## Why

`baseline-android-v2rayng-specs` 已把 Android 原版的 7 个能力域固化为可追溯规格，但鸿蒙实现（`v2rayNG/harmony/`）是在规格之前按阶段补齐的，没有逐条对照记录：哪些需求已实现、哪些只有部分字段、哪些完全缺失、哪些因平台差异不适用，目前只散落在代码和一份盘点文档里。没有这张对照表，就无法证明「迁移不漏」，也无法排出补齐的先后顺序。

## What Changes

- 新增 `harmonyos-conformance` 能力规格：规定一致性矩阵必须逐条覆盖基线需求、状态只能取四值、每个缺口必须映射到带优先级与验证方式的补齐任务、后续补齐必须走独立 OpenSpec 变更。
- 在 `design.md` 中产出鸿蒙实现一致性矩阵：以已发布的 `openspec/specs/` 七份基线规格为唯一对照源，对每条 `### Requirement:` 标注 已实现 / 部分实现 / 未实现 / 平台不适用，并给出代码位置或缺失证据；同时汇总 `tools/harmony-inventory.md` 的 G-1..G-42 缺口。
- 在 `tasks.md` 中按优先级排出补齐任务（P0 阻断/安全/核心路径 → P1 高频功能 → P2 体验与增强），每个任务引用对应需求与缺口编号，并写明目标行为、涉及文件与验证方式。
- 本变更只做对照与规划，不改应用代码；每条补齐实现另立 OpenSpec 变更并重新校验。

## Capabilities

### New Capabilities

- `harmonyos-conformance`: 鸿蒙实现对照 Android 基线规格的一致性矩阵规则、状态口径、缺口到任务的追溯关系与补齐流程约束。

### Modified Capabilities

（无：不修改已发布的七份基线规格。）

## Impact

- 新增 `openspec/changes/harmonyos-spec-conformance/`（proposal、design、tasks、specs/harmonyos-conformance/spec.md）；应用代码、构建产物与现有行为不变。
- 归档后 `openspec/specs/` 新增 `harmonyos-conformance` 能力；矩阵成为后续补齐与验收的对照入口。
