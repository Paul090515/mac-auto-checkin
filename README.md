# Mac 免费签到助手

一个给 Codex 使用的 macOS Skill。可以查看豆包与 WorkBuddy 的当天记录，在其他 Mac 应用里发现可能的免费签到入口，也可以在你明确授权后操作前台官方客户端。

**默认只读。** 安装 Skill 不会创建定时任务、启动客户端、设置登录项或领取奖励。它无法在豆包或 WorkBuddy 完全关闭时静默签到。

| 功能 | 触发方式 | 会操作客户端吗 |
| --- | --- | --- |
| 状态与回执 | 运行状态查询 | 只读本机记录 |
| 菜单栏发现 | 你切换应用或前台窗口内容发生变化 | 只读当前窗口，新入口留在菜单栏 |
| 单次签到 | 明确指定一个已在前台的官方客户端 | 可能进入活动页并领取一次 |
| 打开时自动签到 | 单独启动监听命令后，你将指定应用切到前台 | 每个北京时间自然日最多启动一轮检查 |

## 安装 Skill

建议使用 macOS 13 或更新版本，安装 Xcode 命令行工具。状态查询需要 Python 3.9 或更新版本，构建原生组件需要 Swift 编译器和 macOS SDK。所有 Python 脚本只用标准库。

```sh
skills="${CODEX_HOME:-$HOME/.codex}/skills"
mkdir -p "$skills"
git clone https://github.com/Paul090515/mac-auto-checkin.git "$skills/mac-auto-checkin"
cd "$skills/mac-auto-checkin"
/usr/bin/python3 -I -B scripts/status.py
```

在新会话里可以这样说。

> 用 $mac-auto-checkin 看看今天豆包和 WorkBuddy 签到了吗，列出有明确回执的到账数。只查记录。

> 用 $mac-auto-checkin 检查发现助手是否运行，列出待查看的免费奖励入口。不要打开应用或点击。

首次使用时可能没有运行状态，此时 `unverified` 表示无法验证助手进程。仅安装 Skill 不会自动运行任何程序。下面的构建命令均在仓库根目录执行，只把产物写到新的空目录。两种工具互相独立，按需选择。

## 只读发现

```sh
out="$(mktemp -d)"
/bin/sh scripts/build-discovery.sh "$out"
mkdir -p "$HOME/Applications"
if test ! -e "$HOME/Applications/签到助手.app"; then
  mv "$out/签到助手.app" "$HOME/Applications/"
  open "$HOME/Applications/签到助手.app"
fi
```

如果已有同名应用，示例会保留它。请先核对版本和功能。旧版可能包含不同的触发方式。本机编译会重新签名，升级后 macOS 可能要求重新确认权限。

1. 在「系统设置 → 隐私与安全性 → 辅助功能」允许「签到助手」。辅助功能属于系统级权限，建议先审阅代码。
2. 自行打开其他应用中的签到页面。助手检查当前聚焦窗口，只在同一区域识别到每日签到、奖励证据和唯一可用按钮时记录候选。
3. 从菜单栏的圆圈对勾查看「已发现的签到入口」，可以忽略或恢复单个应用。关闭发现开关可以暂停，退出助手即可停止本次监听。

只扫描能核验开发者签名、安装在系统或用户 Applications 目录的普通应用。跳过豆包、WorkBuddy、系统界面和常见浏览器、聊天、编辑及密码管理工具。远程网页、图片按钮、未暴露辅助功能控件的页面可能无法识别。它不会点击、截屏、遍历后台窗口或替你导航。发现候选也不能证明尚未领取。

## 可选的前台签到

这是独立的命令行工具。只在确认本人账号、活动规则允许且你接受自动点击时启用。请先阅读 [豆包活动规则](https://lf3-cdn-tos.draftstatic.com/obj/ies-hotsoon-draft/incentive-campaign-rules/f7f2c423-c770-44e7-9be4-bd67a28f074e.html) 和 [WorkBuddy 客户端入口说明](https://www.workbuddy.cn/docs/workbuddy/From-Beginner-to-Expert-Guide/Function-Description/Setting)，以当前客户端内的活动条款为准。不能确认许可时只使用只读功能。非官方自动化可能导致资格或奖励被撤回。

```sh
runner="$(mktemp -d)"
/bin/sh scripts/build-claim.sh "$runner"
"$runner/mac-checkin" --help
```

可执行文件和同目录的 `guard.py` 必须一起保留。执行工具使用 macOS 辅助功能，终端或执行宿主可能需要单独授权。工具不会自动打开系统设置或替你授权。

选择一种模式，每次只指定一个应用。以下命令会允许操作前台客户端。

```sh
# 只检查一次。运行时 WorkBuddy 必须已经在前台，否则跳过。
"$runner/mac-checkin" workbuddy --once --confirm-free-claim

# 持续等待你将 WorkBuddy 切到前台，按 Ctrl+C 停止。
"$runner/mac-checkin" workbuddy --on-open --confirm-free-claim
```

豆包使用 `doubao` 参数，需要在本地设置 `MAC_CHECKIN_DOUBAO_NAME` 为本人在界面上显示的昵称。示例使用交互输入，避免把昵称写入仓库或命令历史。

```sh
printf '豆包显示名 > '
IFS= read -r account
MAC_CHECKIN_DOUBAO_NAME="$account" "$runner/mac-checkin" doubao --on-open --confirm-free-claim
```

如需在本轮完成后进入明细页核对，才在命令末尾添加 `--verify-receipt`。进入设置可能改变当前客户端显示的页面。客户端路径限定为 `/Applications/Doubao.app` 和 `/Applications/WorkBuddy.app`，程序还核对签名、进程和窗口。WorkBuddy 仅支持个人版。请勿在监听期间切换登录账号，同一应用的多个账号共享当天的去重记录。

监听只响应后续前台激活事件，不会自行拉起应用、切换前台或唤醒电脑。当天首次处理失败后不会自动轮询。程序不会绕过验证或登录。豆包适配器沿用本期活动的本地截止保护，超过北京时间 2026 年 12 月 31 日会停止。该日期不代表平台承诺的活动期限。

## 记录和数额

数据保存在当前用户的 `~/Library/Application Support/DailyCheckin/`。只读助手的运行状态和候选列表分别存于 `helper.json`、`reward-apps.json`。候选含应用标识、安装位置、按钮短标签、匹配摘要和忽略状态。执行工具只在本地保存按日去重记录和回执，使用 `records/`、`receipts/`。工作目录没有这些个人数据。已有暂停标记会阻止执行，不要为重新提交而删除记录。

| 状态 | 含义 |
| --- | --- |
| `confirmed` | 已看到提交成功的证据，金额可能仍未知 |
| `already` | 当时已签，跳过了领取 |
| `pending` | 已预留或提交结果未确定，禁止再次领取 |
| `unknown` | 缺少可核实的数额，不能按零计算 |

查询只汇总北京时间当天的本地证据。状态工具只把核实过的明细数额列为到账数。成功提示、活动标价和总余额的含义不同。不要把本机的应用支持目录、截图或账号资料提交到 GitHub。

## 离线验证

```sh
/bin/sh tests/run.sh
```

使用合成界面和临时目录检查候选识别、权限边界、日期切换、并发去重、重复提交、回执解析和参数校验，并编译两个原生组件。测试不会给真实账号签到。官方客户端升级可能导致控件变化，未匹配时工具会停止。
