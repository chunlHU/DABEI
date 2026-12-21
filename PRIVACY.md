# 隐私说明

适用于：大备读书（Dabei Reader）v0.9.16 测试版
更新日期：2026-12-14

一句话：**大备读书不收集你的任何个人信息。你的书、笔记和阅读记录只存在你自己的手机上。**
只有你自己开启并使用"AI 问答"和 AI 重画照片（笔记卡片的"AI 定制"）时，提问用到的内容、你选的照片才会发给**你自己选的** AI 服务商；
只有你自己开启"多端同步"时，书架、进度和笔记才会存进**你自己的**网盘（见第四节）。

English summary at the end.

---

## 一、我们不收集什么

- 不需要注册、登录，没有账号。
- 不接入任何统计、广告、推送、崩溃上报或其他第三方数据 SDK。
- 不读取设备标识（IMEI、Android ID、广告 ID、MAC 地址等），不读取通讯录、位置、短信、相册。
- 书的文件和正文不会上传到我们的服务器（我们也没有这样的服务器）。只有你使用"AI 问答"提问时，相关的正文片段会发给你自己设置的 AI 服务商（见第四节）。
- 我们没有收集用户数据的服务器。

## 二、存在你手机上的东西

这些数据都放在 App 自己的私有文件夹里，别的 App 看不到；卸载 App 时会被系统一起删除。

| 内容 | 说明 |
|---|---|
| 你导入的书 | 导入时复制一份到 App 文件夹（MOBI / AZW3 复制时转成 EPUB），手机里原来那份不动 |
| 阅读进度、书架、书单、标签、设置 | 存在 App 的本地数据库里 |
| 隐藏书单的密码 | 只存加盐计算后的结果（PBKDF2-HMAC-SHA256），不存密码本身；只在这台手机上（进 App 的备份文件，不同步）。隐藏书单只是不在书架、笔记里显示，书和笔记本身没有加密 |
| 笔记、划线、语音笔记的录音 | 本地数据库和 App 文件夹里 |
| PDF 的摘录图片、涂鸦、文献信息 | 框选摘录和涂鸦页的截图存在 App 文件夹里（进 App 的备份文件，不同步，换手机时按 PDF 重新画）；涂鸦的笔迹和你填的文献信息存在本地数据库里 |
| 头像、书架语录背景图、笔记卡片的图片 | 你自己选的图片，复制一份到 App 文件夹；书架语录的背景图去掉时文件跟着删掉。"AI 定制"卡片的照片和画好的图只在这次生成卡片时用，关掉卡片页就删掉 |
| AI 设置和聊天记录 | 你存下的 AI 模型（语言模型和视觉模型：服务商、接口地址、模型、API Key、累计用量），以及每本书和书房助手的聊天记录；只存在 App 文件夹里，不进 App 的备份文件 |
| 安装编号 | 第一次打开时随机生成的一串字符，只存在本机，用来区分改动来自哪台手机；它不是设备标识，卸载重装就换一个 |
| 多端同步的设置 | 你填的网盘地址、用户名和密码（或 S3 的密钥）；存在 App 文件夹里单独的一个文件，不进数据库，也不进 App 的备份文件 |

App 关闭了系统的自动备份和换机迁移（安卓的云备份、iOS 的 iCloud 备份），以上数据不会被系统传到云端。
需要备份时，你可以在"我的 → 数据与存储"里手动备份：备份文件存进手机的"下载/大备读书"文件夹（iOS 上由你在系统分享面板里选存放的地方，比如"存储到文件"），由你自己保管。

## 三、权限

| 权限 | 用途 | 什么时候申请 |
|---|---|---|
| 网络 | 下载正文字体、检查新版本、AI 问答、AI 重画照片、Wi-Fi 传书、多端同步（见第四节） | 安装时（安卓的网络权限不需要询问） |
| 网络状态 | Wi-Fi 传书时问系统哪个网络是 Wi-Fi，好显示电脑能打开的地址；多端同步传书籍文件前看现在是不是 Wi-Fi；不读取任何标识 | 安装时（不需要询问） |
| 所有文件访问（可选） | "扫描文件夹""智能扫描"时列出手机存储里的书（只看文件名、大小和修改时间，不读其他文件的内容）；只有你勾选导入的书才会被复制进 App | 第一次扫描时，先说明用途再跳到系统设置由你开启；不开也能用系统的文件夹选择器扫描单个文件夹 |
| 麦克风 | 录语音笔记；录音只存在手机上 | 第一次录语音笔记时，先说明用途再询问；拒绝不影响其他功能 |
| 前台服务、唤醒锁 | 听书时在后台继续朗读，通知栏和锁屏显示播放控制 | 安装时（不需要询问） |
| 本地网络（iOS） | Wi-Fi 传书时让电脑连上手机；连接你自己设置的局域网网盘（NAS）或 AI 服务。不扫描、不查找局域网里的其他设备 | 第一次用到时由系统询问；拒绝后 Wi-Fi 传书和局域网里的服务连不上，其他功能不受影响 |
| 添加照片（iOS） | 把笔记卡片存进相册；只能添加图片，看不到相册里已有的照片 | 第一次点"保存"卡片时由系统询问；拒绝不影响其他功能（还可以用"分享"） |
| 面容 ID / 指纹（生物识别） | 隐藏书单：打开"用面容 / 指纹解锁"后用来打开隐藏书单；忘了隐藏书单的密码时验证身份后重设（也可以输手机的锁屏密码）。验证由手机系统完成，App 只知道通过没通过，拿不到也不保存面容、指纹数据 | 安卓：安装时（不需要询问）；iOS：第一次用面容 ID 时由系统询问；拒绝不影响其他功能，照样可以输隐藏书单的密码 |

"从本机导入"、选择备份文件和字体文件、头像和卡片图片用的是系统自带的文件选择器和照片选择器，只能拿到你选中的文件，不需要存储或相册权限。

## 四、联网

这一版有七种联网。前三种不发送你的书、笔记或任何个人信息；后四种只在你主动使用时发生：

1. **检查新版本**（安卓）：打开 App 时，最多每 12 小时一次，读取官网上的版本清单 `https://dabeidushu.com/version.json`
   （里面只有最新的版本号、更新说明和下载地址）。有新版本时提示你，点"去下载"才会用浏览器打开下载地址。
   可以在"我的 → 版本"里关掉"自动检查更新"。
2. **下载正文字体**：你在设置里选用某种正文字体（宋体、楷体、仿宋，或英文字体），或在年度阅读报告页点"下载"思源宋体，并确认下载时，App 会从公开的字体镜像下载字体文件，
   依次尝试 registry.npmmirror.com、unpkg.com、cdn.jsdelivr.net。下载完会核对文件的校验值。
3. **书库**：打开"书库"时，最多每 6 小时一次（下拉可以马上刷新），读取官网上的书目 `https://dabeidushu.com/library/catalog.json`
   （里面只有书名、作者、简介和文件的大小、校验值）和书的封面，存在手机的缓存文件夹里；
   你点"下载"时，从官网下载那本书的 EPUB 文件，下载完核对大小和校验值，再像导入一本书一样放进书架。
   只连 dabeidushu.com，不发送你书架上的书或其他任何信息。官网上的书都是大备读书重新排版的公有领域作品。

4. **AI 问答**（可选，默认关闭）：只有你在"设置 → AI 助手"里填好自己的服务商和 API Key 后才能用；
   只在你提问、点"测试连接"或"获取模型列表"时联网，把下面的内容通过 HTTPS 发给**你设置的**服务商（比如 api.deepseek.com），不会在后台上传
   （"测试连接"只发一句"你好"，"获取模型列表"只带上你的 API Key）。
   第一次向某个服务商提问前，App 会先说明要发送哪些内容、发给谁，你同意后才发送（问这本书和书房助手分开问；同意过的服务商记在本机，换了服务商再问）：
   - 阅读中提问：这本书的书名、作者、你已读部分的目录和正文片段（最多约两万字），不发送还没读到的部分（PDF 是已读页面的文字层，扫描版没有文字）；
     资源类型是文献的（或你在"设置 → AI 助手 → 问这本书时防剧透"里关掉的类型），还没读到的部分也会一起发送，总字数上限不变；
   - 书房助手（书架、笔记页右下角的 AI 小圆按钮）：书架上的书名、作者、标签、阅读状态和进度、书单、读完的纸质书、阅读时长，以及笔记全文（可在设置里关掉，关掉后只发每本书的笔记条数）；
   - 你的问题和同一窗口里最近的几轮对话；
   - PDF 的"AI 誊写"：你在一条 PDF 摘录上点"AI 誊写"时，把**这一块摘录的图片**和一句"请原样誊写"的提示发给你设置的服务商（模型要能看图），
     不发送书名、笔记或其他页面；第一次发给某个服务商前，App 会先说明并征得你同意。

   服务商如何保存和使用这些内容，以它自己的隐私政策为准；费用由服务商按用量向你收取。API Key 只存在手机上，只发给你设置的那个地址。
5. **AI 重画照片**（可选，默认关闭）：笔记卡片的"AI 定制"用。
   只有你在"设置 → AI 助手 → 视觉模型"里添加了自己的服务商和 API Key 后才能用；
   只在你点"生成"时联网，通过 HTTPS 把**你选的那张照片**（缩小到长边 1280 像素）和风格提示词发给你设置的服务商
   （火山方舟 ark.cn-beijing.volces.com 或阿里百炼 dashscope.aliyuncs.com），再把画好的图下载回手机
   （阿里百炼返回的是它自己存储上的临时链接，从那个地址下载）。笔记的文字、书名都不会发送。
   第一次把照片发给某个服务商前，App 会先说明并征得你同意。服务商如何保存和使用上传的照片，以它自己的隐私政策为准；费用由服务商按张向你收取。
6. **Wi-Fi 传书**：打开"导入 → Wi-Fi 传书"那一页时，App 在手机上开一个只在局域网里能访问的网页，让同一 Wi-Fi 下的电脑把书传到手机。
   它不连接互联网；离开这一页或 10 分钟没有传书会自动关闭。开着时同一网络里的其他设备也能打开这个网页上传文件，所以请在自己信任的网络里使用。
7. **多端同步**（可选，默认关闭）：只有你在"我的 → 多端同步"里填好**你自己的** WebDAV（如坚果云、NAS）或 S3 兼容存储（如 Cloudflare R2、阿里云 OSS）后才会联网，
   只连你填的那个地址，不经过我们的服务器（我们也没有这样的服务器）。在打开 App、回到前台、退到后台、离开阅读页和你点"立即同步"时，把下面的内容存进你网盘的"大备读书"文件夹，再读回其他手机存进去的：
   - 书架上的书名、作者、格式、大小、分组、标签、阅读状态，阅读进度和位置，笔记和划线（框住的原文、你写的内容、标签、颜色），PDF 上的涂鸦笔迹和文献信息，笔记之间的关联，书单，净化规则，读完的纸质书；
   - 一串随机生成的设备文件夹名和手机系统类型（如 android），用来区分是哪台手机写的；
   - 打开"同步书籍文件"时（默认关闭），还有书籍文件本身，只在连着 Wi-Fi 时传。

   语音笔记的录音、头像和图片（包括 PDF 摘录的截图）、AI 设置和聊天记录、App 设置都不同步。数据以文件的形式存在你的网盘里，由你和网盘服务商保管；停止同步时手机上和网盘里的数据都保留，
   不想要了可以直接在网盘里删掉"大备读书"文件夹。密码只发给你填的那个地址；如果填的是 http（不加密）的地址，App 会提示只在家里的局域网用。

和访问任何网站一样，除了 Wi-Fi 传书，其他几种联网的服务器都能看到你的网络地址（IP）。"书库"里安装包自带的书，加入书架不联网。除此之外，App 不会主动联网。

## 五、交给其他 App 的情况（都由你主动发起）

- **分享、导出**：分享笔记卡片、导出笔记、发送备份文件时，文件交给你在系统分享面板里选的 App（比如微信）。
- **翻译**：选中文字后点"翻译"，这段文字交给你手机里能处理文字的应用（比如翻译软件）；iOS 上交给系统自带的翻译（由苹果在手机上处理）。
- **听书**：朗读的文字交给手机系统设置里选定的朗读引擎处理。大多数手机自带的引擎在本机合成；如果你装了需要联网的第三方朗读引擎，是否联网由那个引擎决定。

## 六、以后的变化

以后如果增加需要联网的功能，会是可选的：只有你主动开启并同意后才使用，届时会先更新这份说明，写清楚传什么、存在哪里。

## 七、儿童

App 不收集任何人的个人信息，也包括儿童。

## 八、联系

对这份说明有疑问，可以在 GitHub 上提 Issue：https://github.com/chunlHU/DABEI/issues ，或发邮件到 dabeidushu@gmail.com。

---

## English summary

Dabei Reader collects **no personal data**. There is no account, no analytics, no ads and no third-party data SDK, and device identifiers are never read. Books, notes, reading progress, recordings and AI settings (including your API keys and chat history) are stored only in the app's private folder on your phone; system cloud backup is turned off for this data, and the in-app backup writes a file to your phone's Download folder (on iOS, wherever you choose in the share sheet) for you to keep. The microphone is used only to record voice notes, after you are asked; on iOS, "add photos" access is used only to save a note card to Photos, and cannot see your existing photos, and local network access is used only for Wi-Fi transfer and for the LAN storage or AI service you set up yourself. Face ID / fingerprint is used only to open the hidden booklist (if you turn it on) or to reset its password; the system does the check and the app never sees biometric data. The hidden booklist password is stored only as a salted hash on this phone. Optional all-files access is used only to list book files (names, sizes, dates) when you scan a folder. Network access: checking the official site for a new version (at most every 12 hours on Android; can be turned off) and downloading a reading font (Chinese or English, chosen in Settings or offered for the annual report) from public mirrors (registry.npmmirror.com, unpkg.com, cdn.jsdelivr.net) when you choose to; and the in-app Library, which reads the book list and covers from the official site (at most every 6 hours, or when you pull to refresh) and downloads a book from it only when you tap Download, checking its size and checksum; none of which sends anything about you; the optional AI Q&A, which only when you ask a question sends the book's title, the part you have already read (for papers and web pages, or types you exclude from the spoiler guard, the rest of the text too, within the same size limit) (or your shelf, reading records and notes) and your question to the AI provider you configured yourself, after you agree once per provider, and "AI transcribe" on a PDF excerpt sends only that excerpt image (after you agree once per provider); the optional AI repaint (for note cards and the shelf motto background), which only when you tap Create sends the photo you picked (downscaled) and a style prompt to the image provider you configured yourself, then downloads the picture; Wi-Fi transfer, a local web page served on your Wi-Fi network only while that screen is open; and the optional multi-device sync, which only after you enter **your own** WebDAV or S3-compatible storage stores your shelf metadata, reading progress, notes, highlights, booklists, cleanup rules and finished paper books (and, if you turn it on, book files over Wi-Fi only) in a "大备读书" folder there, talking only to the address you entered. Voice recordings, images, AI settings and app settings are never synced, and the storage password is kept in a separate file that is not part of the app's backup. Sharing, translation and text-to-speech hand data to apps or engines you choose. Questions: open an issue on GitHub or email dabeidushu@gmail.com.
