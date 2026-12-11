# 亲友斗地主

面向 iPad 的原生离线斗地主，经典大字单排默认布局、超大双排、中文报牌、牌桌音效和本地电脑。

完整产品方案见 [docs/DESIGN.md](docs/DESIGN.md)。实现进度和限制见 [docs/STATUS.md](docs/STATUS.md)。

## 本地检查与 Mac 试玩

需要 Swift 6.0+，macOS 14+：

```sh
swift test
swift run DoudizhuApp
```

## iPad

安装完整 Xcode，打开 `Doudizhu.xcodeproj`，选择 `Doudizhu` scheme。
选择 iPad 模拟器可运行；安装到自己的 iPad 时，在 Signing & Capabilities 选择自己的开发团队并设置唯一 Bundle Identifier，然后选择设备运行。签名的有效期与维护方式取决于所选开发者账户。

新增或重命名 App 的 Swift 源文件后可重新生成工程：

```sh
python3 scripts/generate_xcode_project.py
```

项目无第三方依赖。当前电脑为本地启发式策略，并未集成 DouZero；主要报牌使用随包原声录音，未收录的提示使用系统中文语音。完整离线体验需要真机飞行模式验收。

生成可双击的 Mac 试玩包：`sh scripts/package_mac.sh`。本机 CLT 如遇清单问题，在命令前加 `SWIFT_EXEC_MANIFEST="$PWD/scripts/manifest-compiler.py"`。

原声音频来源与校验记录见 [THIRD_PARTY/README.md](THIRD_PARTY/README.md)，运行 `python3 scripts/check_audio.py` 可验证全部录音。

## 免费账号一键重新安装到 iPad

首次准备：安装并打开 Xcode，完成 Apple 许可与初始设置；在 Xcode 设置登录 Apple 账号，打开 `Doudizhu.xcodeproj`，在 Signing & Capabilities 中勾选自动签名、选择 Personal Team，并按需要设置唯一 Bundle Identifier。连接并解锁 iPad，在 iPad 上信任 Mac、按需打开开发者模式，然后先在 Xcode 中成功运行一次。iPadOS 必须为 17 或更新版。

之后连接 iPad 并解锁，双击项目根目录的 `一键安装到iPad.command`。脚本自动签名、构建并覆盖安装，不会主动卸载 App；若连接多台 iPad 会要求选择。免费账号配置通常 7 天到期，到期后重复此操作。脚本不保存 Apple 密码；账号验证、首次注册、开发者模式、信任提示仍可能需要本人操作。详细构建日志位于 `.build/ipad-install.log`。如果 Xcode 位于非默认路径，可在终端通过 `DOUDIZHU_XCODE_PATH` 指定 `Xcode.app` 路径。

已在 iPadOS 18.7.2 的 iPad 上验证构建与覆盖安装；免费账户到期后的续签流程和覆盖安装后的存档完整性尚未单独验证。请勿在未备份重要存档时卸载 App。
