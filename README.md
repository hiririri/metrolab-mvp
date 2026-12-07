# MetroLab · 巴黎地铁锁屏验证
在 Mac 上安装 Xcode、XcodeGen 和 CocoaPods。打开终端进入本目录，运行以下命令。

```sh
# 如已有 IDFM 静态 GTFS 压缩包，在生成工程前运行
python3 import_gtfs.py /path/to/idfm.zip
xcodegen generate
pod install
open MetroLab.xcworkspace
```

GTFS 为可选输入。只做演示或记录样本时可以跳过第一行。数据来源 https://prim.iledefrance-mobilites.fr/jeux-de-donnees/offre-horaires-tc-gtfs-idfm 。更新 metro.json 后重新生成工程并执行 pod install。选 MetroLab target，配置自己的 Team 和唯一 Bundle Identifier，在 iOS 17+ 真机运行。采集器使用原版 LocoKit 的固定提交，其旧依赖在当前 Xcode 上仍需编译验证。

点“回放”会用四站人工样例运行同一推断器，预期结果为 1 号线 Bastille → Saint-Paul → Hôtel de Ville → Châtelet。演示独立于实测记录。真机在前台点“开始记录”，允许精确位置、始终定位和运动权限，然后锁屏出行，出站后继续步行。对照人工记录的线路、换乘站和时间。每个有效定位样本会附带 LocoKit 移动状态，存入应用 Documents/samples.ndjson。可用 Xcode Devices and Simulators 下载应用容器。实测结果保存在 rides.json。

原型通过 2 分钟至 2 小时的有效定位缺口和超过 500 米的端点距离触发推断。触发仅代表可能乘车。持续有定位、重启应用和相邻站短途可能漏记。每端最多选四个邻近站，枚举直达及至多一次同站换乘，用 GTFS 中位站间时间、步行、候车及固定换乘时间估算。未处理运营日、跨站步行换乘和 PRIM 实时到站。候选分数、领先幅度与定位精度门槛均为试验值。地图按已确认行程点亮整条线路。请同时测试地面公交及经过地铁口的步行，记录误确认。尚未进行真机精度或耗电标定。
