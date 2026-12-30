# Pinway 1.3.2

Pinway 是一款虚拟定位修改软件。你可以在 Mac 上选取地图中的一点，将同一坐标应用到本机和已连接的 iPhone 或 iPad，也可以绘制路线，在移动设备上模拟移动。

Pinway is a virtual location changer for macOS. Pick a point on the map to set the same location on your Mac and a connected iPhone or iPad, or draw a route to simulate movement on the mobile device.

## 构建与启动

需要 Apple 芯片 Mac、macOS 27 和安装在 `/Applications/Xcode.app` 的 Xcode 27。首次使用先打开 Xcode 完成组件安装。在仓库根目录运行以下命令。

```bash
PINWAY_DEST="$PWD/build" bash build.sh
open build/Pinway.app
```

构建脚本会对应用进行本地临时签名并验证签名。

## 使用

1. 用数据线连接 iPhone 或 iPad，解锁并信任这台 Mac。如果 Xcode 提示需要开发者模式，请在设备的「设置 → 隐私与安全性」中开启并按提示重启。
2. 在「单点定位」里选择设备和地点，点击「修改定位 · 手机与 Mac」。移动设备接受指令后，按系统提示授权 Mac 同步。
3. 在「路线移动」里依次点击地图添加锚点，点击线段选中它，拖动橙色手柄调整贝塞尔曲线。设置速度后可先预览，再确认发送。路线仅发送到移动设备。滚轮缩放地图，按住中键拖动平移。
4. 测试结束后，保持原设备连接，点击「恢复定位」。如需单独恢复本机，在更多菜单中选择「仅恢复 Mac」。

**退出应用不会自动恢复定位。** Mac 同步属于实验功能，需要管理员授权。它会备份定位服务的偏好设置、写入模拟坐标并重载系统服务，可能影响其他使用定位的应用。系统更新可能改变这一行为。「查找」中的人物共享位置以 Apple 实际采用的位置来源为准。

## 测试

```bash
bash test.sh
python3 TestMac.py
```

Swift 测试覆盖路线采样、距离、撤销、设备解析和坐标处理。Python 测试在临时目录模拟 Mac 偏好设置，检查重复写入、失败回滚和恢复，不会修改系统定位。

Mac 端定位模拟方法参考了 [mac-location-spoofer](https://github.com/TimBitBox/mac-location-spoofer)。
