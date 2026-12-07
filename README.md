# SamoyedPet · 桌面萨摩耶

一只常驻 macOS 桌面的白色萨摩耶。它用动画和状态点显示任务进展，点一下就能看到当前任务和详情。

## 小狗的四种状态

| 待机 | 工作中 | 等待中 | 已完成 |
| :---: | :---: | :---: | :---: |
| <img src="docs/images/dog-idle.png" width="150" alt="灰色状态点的待机萨摩耶"> | <img src="docs/images/dog-running.png" width="150" alt="绿色状态点的工作中萨摩耶，坐在笔记本电脑后"> | <img src="docs/images/dog-waiting.png" width="150" alt="橙色状态点的等待中萨摩耶"> | <img src="docs/images/dog-done.png" width="150" alt="青绿色状态点的已完成萨摩耶"> |
| 轻晃、眨眼 | 两只爪子交替敲键盘 | 加快轻晃和眨眼的节奏 | 跳两下 |

## 安装

需要 **macOS 13 或更新版本**以及 **Xcode Command Line Tools**。如果还没装命令行工具，先在终端运行 `xcode-select --install`，等安装完成后再继续。

在终端执行以下命令下载并安装：

```bash
git clone https://github.com/tanshandz-netizen/desktop-pet.git
cd desktop-pet
./SamoyedPet/install.sh
```

也可以直接下载 ZIP，解压后在项目目录运行 `./SamoyedPet/install.sh`。[下载源码 ZIP](https://github.com/tanshandz-netizen/desktop-pet/archive/refs/heads/main.zip)

脚本会编译应用，安装到 `~/Applications/SamoyedPet.app` 并打开。之后按 **⌘ + 空格**，搜索 **SamoyedPet** 即可重新打开。

## 使用详情卡

<img src="docs/images/card.png" width="320" alt="SamoyedPet 详情卡，显示任务名称、工作状态、最近活动时间和操作按钮">

- **查看任务**。单击小狗打开详情卡，点击外面即可收起。卡片显示任务名称、当前状态、最近活动时间和进展。
- **移动小狗**。按住小狗拖到新位置，应用会记住它的位置。
- **刷新或退出**。使用卡片上的按钮，也可以右键小狗打开菜单。
- **开机启动**。在详情卡勾选「开机启动」，下次登录 macOS 时自动打开。

## 跟随 Muse 旁聊

右键小狗，开启「跟随 Muse 工作状态」，并在 macOS 的「隐私与安全性 → 辅助功能」里允许 SamoyedPet。保留 Muse 右侧的头像状态栏。Muse 的当前动作会以一行文字显示在小狗正下方。小狗会随动作变换姿势和道具。查看屏幕时追着扫描线看，读文件时翻书，写文件时在纸上动笔，搜索时拿放大镜，思考时冒出气泡，等待确认时翻沙漏，一般工作时交替敲键盘。文件更新后，小狗会跳两下并显示对勾和文件数，Muse 回到待机后仍会短暂保留这条提示。

打开小狗的详情卡可以看到当前打开的主聊或旁聊。保持 Muse 右侧的「动态」标签页打开，详情卡还会列出 Muse 正在运行的任务名称。动态面板提供的是一份共同的任务清单。

Muse 打开浮动电脑预览时，即使右侧仍显示「已连接」，小狗也会切换到查看屏幕的场景，下方显示「查看电脑屏幕」。详情卡显示预览窗口提供的具体动作。关闭预览后，小狗会恢复跟随 Muse 右侧的状态。

这个选项读取 Muse Mac 客户端提供的辅助功能状态和窗口标签。关闭选项或实时来源不可用时，宠物会继续读取本地状态文件。

## 更新任务状态

想让小狗显示你自己的任务，可以在项目目录运行以下命令。需要 Python 3。

```bash
python3 update-status.py --task "整理项目资料" --status running --detail "正在检查文件"
python3 update-status.py --status done --detail "资料已经整理完毕"
```

应用每两秒读取一次 `~/Library/Application Support/SamoyedPet/status.json`。首次运行时会显示内置示例。也可以让你自己的脚本写入同一个文件。

| 字段 | 内容 |
| --- | --- |
| `current_task` | 任务名称 |
| `status` | `idle` 待机、`running` 工作中、`waiting` 等待中、`done` 已完成 |
| `detail` | 进展说明 |
| `last_activity` | 最近活动时间，使用 ISO 8601 格式 |
