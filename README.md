# 100diary 100日记

只存在本机的加密日记和人情账本（Flutter，安卓 + iOS）。

- 日记：按月列表、自动保存、搜索
- 记账：个人花销；人情往来（收礼、随礼，按人汇总）
- 应用密码：6 位数字，可用指纹或面容；连错 5 次要等待
- 换手机：导出加密备份，在新手机上导入合并
- 四套主题：夜山、晚霞、晨雾、初雪
- 正式版不申请联网权限，也不进系统云备份

## 代码

- `lib/core/`：数据、加密、存储。每条记录一个 AES-256-GCM 文件，钥匙在系统安全存储里；备份用 Argon2id 从密码派生钥匙，格式见 `crypto.dart`
- `lib/ui/`：界面
- 应用密码只负责锁住界面，不参与数据加密

## 打包

    flutter test
    flutter build apk --release --target-platform android-arm64,android-arm

签名读取 `~/.p2a-keys/key.properties`；没有这个文件时用调试签名，不能发布。

字体为 Noto Serif SC 的 GB2312 子集，许可见 `assets/fonts/OFL.txt`；生僻字由系统字体补上。
