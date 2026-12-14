# MetroScope · 巴黎地铁出行记录

Atlas 可切换地铁、RER、有轨电车或全部线路。RER 和有轨电车的站点以圆点标出。点按线路上的区间，或从区间列表选择，即可查看相邻站名和乘坐次数。全网缩略图优先标注主要站，放大后逐步显示更多。Journal 可确认自动生成的 RER 和 Tramway 候选，或补记没有被采集到的直达行程。Fleet 按交通方式展示各线路的代表车型。各交通方式的地图均按最近 7 天、最近 30 天或全部行程显示个人乘坐频率。点选区间或打开区间列表可查看精确次数。从地图打开记录设置并完成授权，锁屏后可继续采集。在「行程」里选择候选路线、改选或删除，地图会随记录更新。日期按巴黎当地时间计算。

## 构建

部署目标为 iOS 17。使用含 Liquid Glass API 的 iOS 26 或更新 SDK。xtool 开发构建流程如下。

```sh
bash scripts/prepare-ios-build.sh
bash scripts/metro-ios.sh build --sign --ipa
bash scripts/metro-ios.sh run --usb
```

iPhone 通过 USB 连接、解锁并信任开发电脑后可安装。构建脚本会读取已安装的 iPhoneOS SDK 版本并传给链接器，使 iOS 26 及以上设备可以显示原生 Liquid Glass。准备脚本为 GRDB 4.14 的 `strcmp` 调用显式导入 Darwin。在 Mac 上可用 `xcodegen generate` 生成工程，选择 MetroLab scheme 和 iPhone 模拟器运行 XCTest。

## 路线识别和现场验证

地铁行程在普通版和测试版都会按置信度自动记入。识别时按有向相邻站序和时刻表补齐缺少定位的中间站，补齐的站点属于路线推断。同一线路上首尾相接的定位缺口会更新同一条行程。手动确认、改选或删除后，后续定位不会再改写该记录。

连续定位识别地铁时需要中途停站证据，至少两次中途停站才可以仅凭连续定位自动记入。定位缺口会结合端点精度、速度、线路用时和备选路线的得分判断。车辆、骑行或跑步活动会抑制地铁识别。短途、证据不足或路线相近的候选保留待确认，RER 和 Tramway 仍需确认。在行程详情中点按路线文字可预览，点按「确认」或「改选」才会保存。历史数据不会重新推断。

记录设置显示定位接收数、采用数和生成的行程数。开启记录后，LocoKit 在等车时继续接收定位，直到停止记录。测试版还可回放四站样例，以及导出实际产生的诊断文件。回放不计入个人地图。

在巴黎用同一台 iPhone 预先选定覆盖不同线路的 8 趟直达、4 趟一次同站换乘，并另测至少 2 趟公交和 2 次地铁口步行。锁屏乘车，出站继续步行，记录实际时间、线路、起终点、换乘站和 App 的识别结果。分别统计正确自动记入、待确认、漏记和误记。验收要求至少 9 趟正确自动记入，包含至少 2 趟换乘，全部样本和反例的自动误记均为 0。另覆盖短途、定位持续、权限变化、停止及重启，检查跨中断拼接。

续航采用同机 2 小时锁屏采集与相似使用条件下的停采基线，记录系统版本和电量变化。现场精度和续航结果待实测。

## 更新离线路网

App 内置 Île-de-France Mobilités 的 2026-12-09 数据快照。GTFS 采用 Licence Mobilité，轨迹采用 Licence Ouverte 2.0。资源文件保存了来源和 SHA-256。重新生成时先下载两个来源文件，再执行以下命令。

```sh
python3 import_gtfs.py /path/to/idfm-gtfs.zip
python3 scripts/import_metro_geometry.py /path/to/metro-traces.geojson
```

[IDFM GTFS](https://prim.iledefrance-mobilites.fr/jeux-de-donnees/offre-horaires-tc-gtfs-idfm) · [IDFM 轨迹](https://data.iledefrance-mobilites.fr/explore/dataset/traces-du-reseau-ferre-idf/)

区间列表显示所有可统计的站间次数。未能唯一匹配到物理轨迹的区间保留为地图底图，诊断页面显示未能匹配的数量。

RER 与有轨电车的离线地图使用同一份 IDFM 轨迹数据与 [IDFM 站点数据](https://data.iledefrance-mobilites.fr/explore/dataset/emplacement-des-gares-idf/)，均采用 Licence Ouverte 2.0。将两份数据筛选为 `mode in ("RER","TRAMWAY")` 后导出 GeoJSON，可用以下命令更新。

```sh
python3 scripts/import_regional_rail.py /path/to/rail-traces.geojson /path/to/rail-stations.geojson /path/to/idfm-gtfs.zip
```
