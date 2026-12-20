# Tasks：Android v2rayNG 功能规格基线

## 1. 准备

- [x] 1.1 初始化 OpenSpec（`openspec/` 配置、zh-CN 上下文与结构规则）并创建基线变更 `baseline-android-v2rayng-specs`
- [x] 1.2 编写 `proposal.md`：说明动因、7 个能力域范围与影响
- [x] 1.3 编写 `design.md`：能力域边界、规格编写方法、质量门槛与后续一致性矩阵流程

## 2. 能力域规格

- [x] 2.1 `profile-import`：分享链接 / 订阅内容 / 剪贴板 / 文件 / 二维码 / URI 导入解析与导出规格
- [x] 2.2 `profile-management`：配置与分组模型、列表、搜索排序、测速、重命名 / 删除 / 编辑规格
- [x] 2.3 `subscription-management`：订阅添加 / 拉取 / 解析 / 流量信息 / 更新对账 / 自动更新规格
- [x] 2.4 `routing`：路由规则、域名策略、DNS、嗅探、MUX、分片、分应用、仅代理规格
- [x] 2.5 `vpn-service`：VPN 服务生命周期、通知、磁贴、快捷方式、Intent 入口、开机恢复规格
- [x] 2.6 `app-settings`：应用级偏好默认值、主题、语言、日志、备份恢复、关于与更新检查规格
- [x] 2.7 `native-core`：内核集成、协议 / 传输支持、geo 资源与资产、ABI 与分发变体规格

## 3. 校验与发布

- [x] 3.1 运行 `openspec validate baseline-android-v2rayng-specs`：exit 0（`is valid`）；`--strict` 退出 1，86 条 WARNING「Requirement text is very long (>500 characters)」，无 ERROR —— 已如实记录为已知告警，不阻断归档
- [x] 3.2 归档基线变更（`openspec archive`），7 个能力域规格发布到 `openspec/specs/`
- [ ] 3.3 建立 `harmonyos-spec-conformance` 变更：产出需求 → 鸿蒙实现一致性矩阵（已实现 / 部分 / 缺失 / 平台不适用）与按优先级排序的补齐任务清单，并通过校验
