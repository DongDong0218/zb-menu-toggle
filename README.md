# zbmenu —— zb-live 面板「显示 / 隐藏」切换插件

解决一个静态补丁做不到的事：**双击音量键真正切换面板显示与隐藏**。

不修改原 `yimi-v13.dylib`，而是作为第二个 dylib 注入，用 Objective-C runtime 接管两个方法：

| 方法 | 处理 |
|---|---|
| `-[VCamMenuController _onHardwareVolumeChanged:]` | 读 `panelWindow.hidden` **取反**（真正的 toggle），窗口不存在时先 `show` 建窗 |
| `-[VCamMenuController _isMenuForceHidden]` | 恒返回 `NO`，保证没有代码能把面板强制藏掉 |

特点：

- **零依赖**：不用 Logos、不链接 CydiaSubstrate，只用 `method_setImplementation`，巨魔/TrollFools 注入即可运行
- **防抖 0.25s**：连按只算一次
- **重试安装**：插件类可能比本 dylib 晚注册，最多重试 10 秒

---

## 一、构建（不需要 Mac）

### 1. 建仓库

在 GitHub 新建一个空仓库（Private / Public 都行）。

### 2. 上传本目录

把 `zb-menu-toggle/` 里的**全部内容**传到仓库根目录，结构必须是：

```
仓库根/
├── .github/
│   └── workflows/
│       └── build.yml
├── Makefile
├── control
└── Tweak.xm
```

> 注意 `.github` 是隐藏目录，GitHub 网页上传时用 "Add file → Upload files" 拖整个文件夹即可，别漏掉它。

### 3. 跑构建

仓库页面 → **Actions** → 左侧 `build-zbmenu` → 右侧 **Run workflow** → Run。

约 3-5 分钟，构建完成后：

- 进入这次 run → 页面底部 **Artifacts** → 下载 `zbmenu-dylib.zip`
- 解压得到 `zbmenu.dylib`（在 `.theos/obj/arm64/` 或 `arm64e/` 下）

---

## 二、注入（TrollFools）

1. 打开 TrollFools → 选择「抖音」
2. 已注入的 `yimi-v13.dylib` **保留**
3. 追加导入 `zbmenu.dylib`
4. 应用注入
5. 多任务里把抖音**完全杀掉**再打开

### 搭配哪个 yimi 版本

| 用途 | 文件 | SHA-256 |
|---|---|---|
| 破解授权 + 面板默认显示 | `yimi-v13.dylib` = **v10** | `2C56E473C6C645C02607B8BF6E3C2818FB119DC898308836F7E71BB8BE8180FF` |
| 音量键切换 | `zbmenu.dylib` | 本工程构建产物 |

v10 负责「授权放行 + 面板显示」，zbmenu 负责「切换」，两者互补。

> 也可以用 v11 或更早版本，但 v10 是**引擎改动最小**的一版（菜单逻辑只改 `_isMenuForceHidden`），和 zbmenu 冲突最少。

---

## 三、验证

进直播间后：

1. 面板应出现
2. **按一次音量键** → 面板消失
3. 再按一次 → 面板出现

日志（需要 idevicesyslog 或 Console.app）：

```
[zbmenu] loaded pid=1234
[zbmenu] hooked -_onHardwareVolumeChanged:
[zbmenu] hooked -_isMenuForceHidden -> NO
[zbmenu] toggle: hidden 0 -> 1
[zbmenu] toggle: hidden 1 -> 0
```

---

## 四、排错

| 现象 | 原因 / 处理 |
|---|---|
| 日志里没有 `[zbmenu] loaded` | dylib 没被加载：TrollFools 注入是否成功、是否杀进程重启 |
| 有 loaded 但没 `hooked` | `VCamMenuController` 没找到：yimi 插件没加载，或加载晚于 10 秒重试上限（可把 `ZBRetry` 的 20 调大） |
| 有 hooked 但按音量键无反应 | 插件没注册音量通知（`_onHardwareVolumeChanged:` 不被调用）→ 改挂 `_onThreeFingerSwipeDown:` 或 `_onKeyWindowBecameKey:`，见下 |
| 面板出现但一秒后自己消失 | `-hide` 被别处调用 → 在 `ZBInstall` 里追加 hook `-hide` 使其空实现（放弃原版隐藏，全部交给音量键） |
| 切换后面板不刷新 | `setHidden` 后补一次 `setNeedsLayout` / `layoutIfNeeded` |

### 换触发方式（如果音量键回调不触发）

在 `ZBInstall` 里加一段：

```objc
Method t = class_getInstanceMethod(cls, sel_registerName("_onThreeFingerSwipeDown:"));
if (t) method_setImplementation(t, (IMP)ZBVolume);   // 三指下滑 = 切换
```

### 兜底：hook `-hide`

如果面板总是被自动藏掉：

```objc
static void ZBHide(id self, SEL _cmd) { /* 空实现，禁止任何隐藏 */ }
...
Method h = class_getInstanceMethod(cls, sel_registerName("hide"));
if (h) method_setImplementation(h, (IMP)ZBHide);
```

加上后「隐藏」只能由音量键完成，稳定性最高。

---

## 五、为什么非要单独一个 dylib

原二进制的两个事实决定了静态补丁做不到切换：

| 方法 | 行为 |
|---|---|
| `-[VCamMenuController show]` | 开头 `if (panelWindow != nil) return;` —— **幂等**，窗口建好后再调什么都不做 |
| `-[VCamMenuController hide]` | 无条件 `setHidden:YES` —— **不读状态** |
| `-[VCamMenuController _toggleMenuForceHidden]` | tail-call 进 `__ZB_AUTH` 隐藏段 `0x174B2CC`，内部逻辑依赖 `_isMenuForceHidden` 的返回值 |

要「读当前 hidden 再取反」，必须有 `if` 分支。补丁只能替换成 `ret` / `mov w0,#N` / `b` 这类固定指令，**凭空变不出条件判断**，所以只能靠运行时 hook。
