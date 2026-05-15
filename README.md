# 留客本

`留客本` 是一个面向美甲、美睫、纹绣、皮肤管理工作室的小型 iOS 商家工具，核心只解决 4 件事：

- 预约不乱
- 次卡不漏
- 回访不忘
- 尾款不丢

当前目录已经补成 Flutter 工程，并完成一版仅 iOS 的静态界面原型。

## 目录

- `docs/PRD.md`：需求文档
- `docs/brand.md`：命名、定位、图标方向
- `docs/screenshots.md`：App Store 截图文案
- `assets/icon/`：图标源文件和导出文件
- `appstore/metadata/`：iOS 上架元数据
- `scripts/generate_icon.py`：图标生成脚本
- `lib/main.dart`：静态界面原型入口
- `ios/`：iOS 工程

## 当前原型范围

- 启动与引导
- 首页看板
- 预约日历
- 新建预约
- 客户列表
- 客户详情
- 回访列表
- 回访记录
- 设置

## 运行

```bash
flutter pub get
flutter run -d ios
```
