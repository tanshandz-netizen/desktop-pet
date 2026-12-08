# Muse Pet · SamoyedPet

[简体中文](README.md) | **English**

A macOS desktop pet that shows what Muse is doing. The default character is a white Samoyed, and you can create a custom pet from a photo of your cat, dog, family member, or friend.

Check Muse's activity through the pet's animations, status dot, and activity label. Click the pet for task details and progress without repeatedly switching back to the Muse window.

> The project is called **Muse Pet**. The application name, bundle identifier, and data directory retain `SamoyedPet` for compatibility with existing status files and system permissions. Both READMEs describe the same application; its menus are currently primarily in Chinese. Chinese menu labels below help you locate the controls.

## Features

| Feature | What it does |
| --- | --- |
| Work-status synchronization | Reads Muse's current activity from its windows or a local `status.json` file |
| Nine activity scenes | Screen viewing, reading, writing, searching, thinking, waiting for confirmation, celebrating, typing, and idle |
| Task details card | Click to view the current conversation, available running-task information, and progress; click elsewhere to dismiss |
| Photo customization | Crop and remove backgrounds locally, mark both eyes for blinking, and name, switch, rename, or delete custom pets |
| Desktop interaction | A small floating pet with drag-to-move and remembered position; breathing, blinking, and head tilts while idle |
| Night modes | Keep screen-based tasks running behind a black overlay, or turn displays off while background tasks continue |
| Launch at login | Optional, controlled from the details card; disabled by default |

## Nine activity scenes

![Nine Samoyed activity scenes: screen viewing, reading, writing, searching, thinking, waiting for confirmation, celebrating, typing, and idle](docs/images/action-scenes.png)

The pet changes its pose and props with Muse's activity: turning pages while reading, using a pen while writing, holding a magnifying glass while searching, showing thought bubbles while thinking, displaying an hourglass while waiting, typing during work, and jumping to celebrate file updates.

When Muse opens its floating computer preview, the pet turns toward a screen and wears headphones. Closing the preview restores normal Muse status tracking.

## Installation

Requires **macOS 13 or later** and **Xcode Command Line Tools**. The installation script builds the application locally.

If the command-line tools are not installed, run this command and complete the system installation prompt first:

```bash
xcode-select --install
```

Then download and install:

```bash
git clone https://github.com/tanshandz-netizen/desktop-pet.git
cd desktop-pet
./SamoyedPet/install.sh
```

Alternatively, [download the source ZIP](https://github.com/tanshandz-netizen/desktop-pet/archive/refs/heads/main.zip), extract it, and run `./SamoyedPet/install.sh` from the project directory.

The script builds the app, installs it at `~/Applications/SamoyedPet.app`, and launches it. For later launches, press **⌘ + Space** and search for **SamoyedPet**. You do not need to extract or compile it again each time.

Smart photo cutouts use the system foreground-segmentation API on macOS 14 and later. On macOS 13, or if segmentation fails, the app falls back to simple background removal; photos with clean backgrounds work best.

## Getting started

<img src="docs/images/card.png" width="320" alt="Task details card showing Muse activity, the current conversation, and running tasks">

1. **View tasks:** Click the pet to open its details card; click elsewhere to dismiss. Dragging the pet only moves it and does not open the card.
2. **Move the pet:** Drag it to a preferred position. The app remembers its location.
3. **More controls:** Right-click the pet to switch pets, configure status tracking, use night modes, or quit. The details card also provides refresh, blackout, and quit buttons.
4. **Launch at login:** Enable **Launch at login (开机启动)** in the details card. Uncheck it to disable automatic launch.

### Connect to Muse's work status

1. Right-click the pet and enable **Follow Muse work status (跟随 Muse 工作状态)**.
2. In **System Settings → Privacy & Security → Accessibility**, allow **SamoyedPet**.
3. Keep Muse's avatar/status area on the right visible so that the current activity can be read.
4. To show running-task names, keep Muse's **Activity (动态)** tab on the right open.

The label below the pet shows the current activity. The details card displays readable main- or side-conversation information. The Activity panel supplies a shared task list. While the floating computer preview is open, its activity takes priority; closing it restores tracking of Muse's status area.

This integration depends on accessibility information and window labels exposed by the Muse Mac client. Real-time tracking may be unavailable if the window layout changes, required panels cannot be read, or permission is missing. The app then falls back to the local status file. On first launch without a connected live source, bundled sample data is shown with a sample indicator.

## Create a pet from a photo

Photos of cats, dogs, family members, and friends can all be used. Choose a clear, front-facing subject with visible eyes and a simple background for best results.

Right-click the pet → **Switch pet (更换宠物)** → **Create a new pet from a photo… (用照片创建新宠物…)**:

1. Select a photo.
2. Drag a selection around the area to keep and click **Next: Cutout (下一步：抠图)**. Without a selection, the full photo is used.
3. Click the left eye and then the right eye to position the blinking animation.
4. Enter a name and click **Save and switch (保存并换上)**.
5. Switch pets later through **Switch pet (更换宠物)**. Use **Rename… (重命名…)** or the delete option to manage custom pets.

**Photo cropping and background removal run locally; uploading the photo is not required.** Custom pets are stored at:

```text
~/Library/Application Support/SamoyedPet/Pets/<id>/
├── front.png
└── pet.json
```

Custom pets reuse the status dot, details card, dragging, basic animations, and the props and animation logic for the nine activity states. Photo customization produces a cutout; it **does not automatically generate a complete cartoon design or multiple viewing angles**. Without additional images, side-facing, seated, and lying scenes fall back to the front image.

To add poses manually, place `seated.png`, `lying.png`, and `computer.png` in the pet's directory as 512 × 512 transparent PNGs, and add the corresponding eye coordinates under `eyes` in `pet.json`.

## Blackout and display-off modes

| Mode | How to enable it | Display and task behavior | How to restore |
| --- | --- | --- | --- |
| **Blackout** | Click **Blackout (黑屏)** in the details card, or right-click the pet → 黑屏 | Covers every display with a click-through black window and prevents idle display/system sleep. Suitable for Muse tasks that still need to interact with the screen. The pet stays above the overlay. | Click the pet |
| **Turn displays off** | Right-click the pet → **Turn displays off (关闭显示器)** | Puts displays to sleep while preventing idle system sleep. Suitable for background tasks such as builds and scripts that do not require screen interaction. | Move the mouse or press a key |

- The blackout overlay **does not turn off the backlight, does not guarantee complete darkness, and is not a power-saving mode**. It avoids the lock triggered by display sleep; it does not disable every system locking mechanism.
- Turning displays off can reduce display power consumption, but may lock the Mac depending on password settings. A locked screen can block Muse tasks that depend on screen interaction.
- Both modes have a **12-hour** maximum keep-awake period. Neither guarantees operation with the lid closed; closing a MacBook's lid may still put it to sleep.
- Completion time depends on the task and runtime environment. This app does not guarantee that a task will finish before you wake up.
- The blackout windows request exclusion from screenshots and sharing. Whether each capture or recording method honors that setting still needs testing.

## Integrate tasks through a local status file

Your own scripts can update the pet without reading Muse's windows. Requires Python 3:

```bash
python3 update-status.py --task "Organize project materials" --status running --detail "Checking files"
python3 update-status.py --status done --detail "Materials organized"
```

The app reads this file every two seconds:

```text
~/Library/Application Support/SamoyedPet/status.json
```

You can also write the file directly. Use a temporary file and an atomic replacement to avoid partially written JSON.

```json
{
  "current_task": "Organize project materials",
  "status": "running",
  "detail": "Checking files",
  "last_activity": "2026-12-08T10:00:00Z"
}
```

| Field | Description |
| --- | --- |
| `current_task` | Current task name |
| `status` | `idle`, `running`, `waiting` for confirmation, or `done` |
| `detail` | Task progress or a specific activity |
| `last_activity` | Most recent activity time in ISO 8601 format |

## Feedback and contributions

Please [open an issue](https://github.com/tanshandz-netizen/desktop-pet/issues) to report a problem, or submit a pull request. Include your macOS version, reproduction steps, and whether you use Muse window tracking or the local status file.
