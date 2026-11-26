## 改了什么 / What

<!-- 一两句话说明改动 -->

## 为什么 / Why

<!-- 关联的 Issue：#编号 -->

## 怎么测试的 / How it was tested

<!-- 手机型号、做了哪些操作；界面改动请附截图（别露出受版权保护的正文） -->

## 检查 / Checklist

- [ ] `flutter analyze` 零问题
- [ ] `flutter test` 全部通过
- [ ] 核心逻辑改动有对应的测试
- [ ] 界面文案加在 `strings_zh_hans.dart` / `strings_en.dart`，并运行了 `python3 tools/gen_strings.py`
- [ ] 没有新增依赖；或者新增的依赖是宽松许可证，`python3 tools/check_licenses.py` 通过
- [ ] 没有新增联网请求；或者已在说明里写清用途，并更新了 PRIVACY.md
- [ ] 没有提交受版权保护的书籍文件
