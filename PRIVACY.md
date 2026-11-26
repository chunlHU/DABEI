# 隐私说明

适用于：大备读书（Dabei Reader）安卓版 v0.9.0 测试版
更新日期：2026-11-26

一句话：**大备读书不收集你的任何个人信息。你的书、笔记和阅读记录只存在你自己的手机上。**

English summary at the end.

---

## 一、我们不收集什么

- 不需要注册、登录，没有账号。
- 不接入任何统计、广告、推送、崩溃上报或其他第三方数据 SDK。
- 不读取设备标识（IMEI、Android ID、广告 ID、MAC 地址等），不读取通讯录、位置、短信、相册。
- 书的文件和正文**从不上传**到任何服务器。
- 我们没有收集用户数据的服务器。

## 二、存在你手机上的东西

这些数据都放在 App 自己的私有文件夹里，别的 App 看不到；卸载 App 时会被系统一起删除。

| 内容 | 说明 |
|---|---|
| 你导入的书 | 导入时复制一份到 App 文件夹（MOBI / AZW3 复制时转成 EPUB），手机里原来那份不动 |
| 阅读进度、书架、书单、标签、设置 | 存在 App 的本地数据库里 |
| 笔记、划线、语音笔记的录音 | 本地数据库和 App 文件夹里 |
| 头像、书架语录背景图 | 你自己选的图片，复制一份到 App 文件夹 |
| 安装编号 | 第一次打开时随机生成的一串字符，只存在本机，为以后的多设备同步预留；它不是设备标识，卸载重装就换一个 |

App 关闭了系统的自动备份和换机迁移（安卓的云备份、iOS 的 iCloud 备份），以上数据不会被系统传到云端。
需要备份时，你可以在"我的 → 数据与存储"里手动备份：备份文件存进手机的"下载/大备读书"文件夹，由你自己保管。

## 三、权限

| 权限 | 用途 | 什么时候申请 |
|---|---|---|
| 网络 | 只用于下载正文字体和检查新版本（见第四节） | 安装时（安卓的网络权限不需要询问） |
| 麦克风 | 录语音笔记；录音只存在手机上 | 第一次录语音笔记时，先说明用途再询问；拒绝不影响其他功能 |
| 前台服务、唤醒锁 | 听书时在后台继续朗读，通知栏和锁屏显示播放控制 | 安装时（不需要询问） |

选择书籍文件、备份文件、头像图片用的是系统自带的文件选择器和照片选择器，只能拿到你选中的那一个文件，不需要存储或相册权限。

## 四、联网

这一版只有两种联网，都不发送你的书、笔记或任何个人信息：

1. **检查新版本**（安卓）：打开 App 时，最多每 12 小时一次，读取官网上的版本清单 `https://dabeidushu.com/version.json`
   （里面只有最新的版本号、更新说明和下载地址）。有新版本时提示你，点"去下载"才会用浏览器打开下载地址。
   可以在"我的 → 版本"里关掉"自动检查更新"。
2. **下载正文字体**：你在设置里选用某种正文字体（宋体、楷体、仿宋）并确认下载时，App 会从公开的字体镜像下载字体文件，
   依次尝试 registry.npmmirror.com、unpkg.com、cdn.jsdelivr.net。下载完会核对文件的校验值。

和访问任何网站一样，这些服务器能看到你的网络地址（IP）。除此之外，App 不会主动联网。

## 五、交给其他 App 的情况（都由你主动发起）

- **分享、导出**：分享笔记卡片、导出笔记、发送备份文件时，文件交给你在系统分享面板里选的 App（比如微信）。
- **翻译**：选中文字后点"翻译"，这段文字交给你手机里能处理文字的应用（比如翻译软件）。
- **听书**：朗读的文字交给手机系统设置里选定的朗读引擎处理。大多数手机自带的引擎在本机合成；如果你装了需要联网的第三方朗读引擎，是否联网由那个引擎决定。

## 六、以后的变化

以后如果提供多设备同步等需要联网的功能，会是可选的：只有你主动开启并同意后才使用，届时会先更新这份说明，写清楚传什么、存在哪里。

## 七、儿童

App 不收集任何人的个人信息，也包括儿童。

## 八、联系

对这份说明有疑问，可以在 GitHub 上提 Issue：https://github.com/chunlHU/DABEI/issues ，或发邮件到 dabeidushu@gmail.com。

---

## English summary

Dabei Reader collects **no personal data**. There is no account, no analytics, no ads and no third-party data SDK, and device identifiers are never read. Books, notes, reading progress and recordings are stored only in the app's private folder on your phone; system cloud backup is turned off for this data, and the in-app backup writes a file to your phone's Download folder for you to keep. The microphone is used only to record voice notes, after you are asked. The only network access is checking the official site for a new version (at most every 12 hours on Android; can be turned off) and downloading a reading font from public mirrors (registry.npmmirror.com, unpkg.com, cdn.jsdelivr.net) when you choose to; neither sends anything about you. Sharing, translation and text-to-speech hand data to apps or engines you choose. Questions: open an issue on GitHub or email dabeidushu@gmail.com.
