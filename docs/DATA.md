# Data and privacy · 数据与隐私

[English guide](../README.md) · [中文指南](../README.zh-CN.md)

## Local sources

The live server uses `CODEX_HOME`, defaulting to `~/.codex`. It selects the highest numeric `state_*.sqlite` version and uses SQLite read-only mode. It selects unarchived, primary user threads when the relevant columns exist. It reads a display name, timestamps, an identifier and the path of the local event file. A bounded tail of `session_index.jsonl` can supply missing display names. With no usable database the index can supply a partial list that may include stale or archived entries.

`thread_read_receipts.first_unread_turn` supplies the blue dot. A nonempty identifier counts as unread. A row with a null first turn counts as read. No row means unknown. The app does not issue a mark-read operation. A task can have a prior unread answer while a new turn is active. This adapter uses one local profile. Other hosts, accounts or remote threads may not match the sidebar.

`signals.py` inspects bounded sections of recent local event files under `sessions/`. It processes the most recently modified 64 eligible logs from up to 512 mapped paths, within seven days. It returns event categories, timestamps and minute counts. It does not return prompts, model reasoning, commands, command output, paths or answer text. The event stream may omit requests or completion markers. A run with no recognized event for ten minutes may move to follow-up. Explicit requests and optional title markers `[ask]` and `[wait]` can set responsibility. End-of-turn and published records can indicate completion. A published record may belong to an earlier turn when no newer events are available.

The web board stores preferences and starred thread IDs in local browser storage. The native app stores preferences in its own UserDefaults domain. Live titles may contain private text. Use the demo for screenshots and bug reports. The service binds only to loopback. Its per-process request key is available to local clients and is not a user authentication system. Do not expose the service through a network proxy. Hidden-title mode is per client. For server-wide title removal start a separate service with `--redact`. IDs are still used to match tasks. Demo clients do not query the live API.

## Scheduled activity

When available, `sqlite/codex.db` provides active, thread-bound heartbeat schedules and a local run index. Only schedules linked to supported primary conversations appear. Paused, detached and archived work is excluded. Pulse never reads automation prompts or changes a schedule. The planned time uses the nominal timestamp when available. Actual dispatch can vary.

Pulse inspects up to 512 recent entries per relevant thread in the latest numeric `thread_history_*.sqlite`. It checks run records and the matching start header at the indexed offset. Only the latest composer turn receives the manual row. A schedule has its own stable board UUID and keeps the original thread as the Codex destination. Past turns use indexed start and end times. No message or tool text is copied into a summary. Old turns beyond the limit may be absent. Missing or ambiguous data can leave the original thread visible with a partial-data notice. An explicit `[wait]` keeps a manual wait visible. An hourglass alone does not override a completed composer turn in a scheduled conversation.

The local API assigns a conversation's unread dot to at most one row. It never returns the raw schedule slug, turn ID or recurrence rule. Hidden-title requests and `--redact` omit all names, plus each schedule's timing, recurrence and activity details. Status, unread state, row IDs and conversation IDs remain available. Ordinary rows can still include timestamps and activity categories. A filter catches some addresses, links, long numbers and credential-like names. It cannot identify all personal or business names. Use offline demo data when sharing.

## Check a read transition

Choose a test thread that finished with an unread result. Open its Pulse details. The blue dot should remain. Open the same thread in Codex and wait for its local receipt to update. Pulse should reflect the change on its next successful poll. If the sidebar differs, report the app versions, whether the thread was local and the observed state transitions. Never attach a real database or live session logs.

## 本机来源

实时服务读取 `CODEX_HOME`，默认目录为 `~/.codex`。它选择版本号最高的 `state_*.sqlite`，用只读连接获取未归档的用户主会话。能获取相应字段时会排除附属会话和子代理。只使用显示名称、时间、标识和日志路径等必要元数据。缺少名称时可从 `session_index.jsonl` 的有限尾部补齐。只有索引可用时，列表可能缺失任务，或混入已归档的旧记录。

蓝点对应 `thread_read_receipts.first_unread_turn`。有非空标识表示未读，有回执且字段为空表示已读，没有回执行表示未知。Pulse 不发出标为已读的请求。同一会话可能同时有新一轮执行和上一轮未读。该方式读取本机资料，远程会话、其他账号及不同版本的侧栏可能显示不同结果。

日志解析只在 `sessions/` 下进行。最多检查 512 条映射路径，从七天内的候选文件中读取最近更新的 64 个。只返回操作分类、时间和分钟计数，不返回提示词、内部推理、命令、输出、路径或回答正文。静默超过十分钟可能转为待跟进。明确的请求事件和可选标题前缀 `[ask]`、`[wait]` 可帮助识别待处理和等待中的任务。操作记录不完整时，上一轮发布记录可能影响完成状态。

网页把偏好和星标会话标识保存在当前浏览器。原生应用使用独立的系统偏好域。真实会话标题本身可能包含私人信息，分享截图请使用演示模式。服务只监听本机回环地址，请勿反向代理到公网。随机请求键供本机客户端使用，不提供多用户身份验证。隐藏标题只影响当前客户端。想让整个服务不返回标题，可单独使用 `--redact` 启动。任务标识仍用于关联记录。

## 定时任务

本机存在 `sqlite/codex.db` 时，看板读取已启用、绑定主会话的定时计划和触发记录。已暂停、无关联或属于归档会话的计划不显示。看板不读取计划提示词，不修改计划。优先显示计划时间，实际触发可能有偏差。

看板从编号最高的 `thread_history_*.sqlite` 中回看相关会话的最近 512 轮，按运行记录和指定位置的开始事件核对来源。每个会话只保留最近一轮手动请求。每项计划有独立的看板标识，打开 Codex 时使用原会话标识。过去的轮次使用索引中的开始和结束时间，不复制对话或工具正文作为摘要。超出回看范围的旧轮次可能缺失。来源不足时可能保留原会话并提示数据不完整。明确的 `[wait]` 可保留人工等待状态。含定时任务的对话中，单独的沙漏图标不会覆盖已结束的手动轮次。

同一会话在本机接口中至多有一行带未读蓝点。接口不返回原始计划代号、轮次标识或完整重复规则。请求隐藏标题或启用 `--redact` 后，所有名称和定时任务的时刻、频率及活动明细都会移除。状态、未读、行标识和会话标识仍会保留，普通任务仍可包含时间和操作类别。内置过滤能拦截部分邮箱、链接、长号码和疑似凭据，无法识别所有人名或业务名。对外展示请使用离线演示。

## 核对已读变化

选一条有新结果的测试会话。先打开 Pulse 详情，蓝点应保留。再去 Codex 打开同一会话，等本地回执更新，下一次成功同步后蓝点应消失。若与侧栏有差异，反馈时只描述版本、是否为本机会话和状态变化，请勿附真实会话库或日志。

