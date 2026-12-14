/// 版本号，和 pubspec.yaml 的 `version` 一致（`test/app/app_info_test.dart` 会核对）。
const appVersion = '0.9.16';

/// 构建号（安卓的 versionCode，pubspec.yaml 里 `+` 后面的数）。
/// 每发一版都必须变大：安卓不允许用构建号更小的安装包覆盖安装。
const appBuild = 916;

/// 官网（我的 → 官方网站）
const websiteUrl = 'https://dabeidushu.com';

/// 反馈用的 QQ 群（我的 → QQ 群反馈）：群号，和加群链接（QQ 会接管这个链接）
const qqGroupNumber = '1042491394';
const qqGroupUrl = 'https://qm.qq.com/q/Tl9FxvZOgI';

/// 小红书主页（我的 → 小红书反馈）
const xhsUrl = 'https://xhslink.com/o/8P5zFB9VKEj';

/// 版本清单：检查更新时读取。里面只有最新版本号、更新说明和下载地址，App 不会往这里发送任何信息。
const updateManifestUrl = 'https://dabeidushu.com/version.json';

/// 在线书库：书目、封面和书都放在官网的这个文件夹下（书库后台上传）。
/// App 只读书目和封面、下载用户点了的书，不往这里发送任何信息。
const libraryBaseUrl = 'https://dabeidushu.com/library/';

/// 更新清单里的下载地址只认这几个网站（清单被人改了也不会把用户引到别处）。
/// 以 `.` 开头的表示这个域名下的所有子域名（比如以后单独的下载域名 dl.dabeidushu.com）。
const updateHosts = {'dabeidushu.com', '.dabeidushu.com', 'github.com'};

/// [host] 是否在 [hosts] 里（`.example.com` 匹配 example.com 的任意子域名）
bool hostAllowed(String host, Set<String> hosts) {
  final h = host.toLowerCase();
  if (h.isEmpty) return false;
  for (final e in hosts) {
    if (e.startsWith('.') ? h.endsWith(e) : h == e) return true;
  }
  return false;
}
