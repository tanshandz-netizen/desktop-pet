# SamoyedPet

一只常驻 macOS 桌面的白色萨摩耶。它通过动画和状态点显示任务进展，点击小狗可以查看详情。

## 安装

需要 macOS 13 或更新版本，以及 Xcode Command Line Tools。如未安装命令行工具，先运行 `xcode-select --install`。然后在仓库根目录运行：

```bash
./SamoyedPet/install.sh
```

脚本会编译应用、安装到 `~/Applications/SamoyedPet.app` 并打开。以后可以用聚焦搜索打开 SamoyedPet，也可以运行 `open ~/Applications/SamoyedPet.app`。

## 使用

- 点击小狗打开或收起详情卡，点击外面也可以收起。
- 拖动小狗可以移动它，应用会记住位置。
- 绿色表示工作中，小狗会敲键盘。橙色表示等待。青绿色表示完成，小狗会跳两下。灰色表示待机。
- 详情卡提供刷新、退出和开机启动选项。右键小狗也可以刷新或退出。

## 更新任务状态

应用每两秒读取一次 `~/Library/Application Support/SamoyedPet/status.json`，包含任务名 `current_task`、状态 `status`、详情 `detail` 和 ISO 8601 格式的活动时间 `last_activity`。状态值为 `running`、`waiting`、`done` 或 `idle`。首次使用时会显示内置示例。

可在仓库根目录用 Python 3 写入状态：

```bash
python3 update-status.py --task "整理项目资料" --status running --detail "正在检查文件"
```
