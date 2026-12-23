# HMGO

鸿蒙原生围棋复盘工具。使用 ArkTS、ArkUI Canvas 和 C++ N-API，KataGo 在独立线程上使用 Eigen 和本机 CPU 推理。应用未申请联网权限。

## 当前版本 1.1（内部版本 2）

- 首页可拍照或从相册选择棋盘。用正方形框选完整棋盘后，自动定位网格、判断 9、13、19 路并逐点分类。无需点选四角，可指定路数重试、点按纠错。分别统计黑白棋子与围空，双方相邻的空区和贯通四边的空区列为未定。死子需手动移除，合计未扣贴目。形势图仅在归属明确的空点和预计死子上显示标识。逆光、强反光和遮挡可能造成误识别。选择行棋方后以摆子局面开始复盘。
- 支持宽、高各 2 至 19 的 SGF、根局面范围摆子、落子前的分节点摆子和 VW 局部视图。多个可见区域以外接矩形显示。可切换至全盘，分析按 SGF 原始尺寸进行。暂不支持落子后的中途摆子。
- 手机窄窗纵向排列，平板宽窗并排显示棋盘与分析。设置分为外观、分析、声音、关于。外观支持自选主题色、坐标和棋具。
- 分析预设依次为最低（B6，32/8）、普通（B6，128/16）和深度（B10，512/64）。数字依次表示单局面与全盘每手访问量。可单独配置候选点，展开专业参数微调。

### 拍照数子实现与验证

设备端 C++ 以两个方向的直线投票和透视间距拟合定位棋盘，再用 [KifuCam 的 nn_bew 模型](https://github.com/hauensteina/kifu-cam/blob/master/Assets/nn_bew.mlmodel) 对 23×23 RGB 图块分类。权重来自 Andreas Hauenstein，随包保留 [MIT 许可](entry/src/main/resources/rawfile/KifuCam-LICENSE.txt)。用 NumPy 和 coremltools 8.3 的 protobuf 模块执行 `python tools/convert_stone.py nn_bew.mlmodel` 可重新生成权重。

用 C++17 编译 `c++ -O3 -std=c++17 -Ientry/src/main/cpp tests/vision.cpp -o check`，安装 NumPy、Pillow 后执行 `python tests/vision.py ./check go_board_8.png`。最后一个参数是可选的[公开实拍样本](https://github.com/skolchin/gbr/blob/master/img/go_board_8.png)。测试包含 18 个模拟网格，实拍样本另作人工逐点核对。它们不能代表所有拍摄条件。建议正对棋盘，保留四角并避免反光。

## 历史版本 1.2.2 棋谱导入与导航

选择 SGF 后通过系统文件描述符分块读取，只打开一次文件。解析成功后显示主线手数。开局时可用下一手和末手，切换分支、导入、前进和后退都会重新判断按钮状态。真机上已验证 94 手 SGF 的解析及前后导航。

## 历史版本 1.2 走子与着手评价

- 棋盘下方是开局、上一手、下一手、末手、停着。按下时缩放并变色，当前不可用的操作会置灰。正常落子、向前播放和提子使用短音效，可在设置中关闭落子声音。系统音量由设备控制。
- 实时分析、形势、手数使用独立开关。点「全盘分析」后，按当前分支统计全部、黑棋和白棋的评价。点类别展开具体手数和坐标，再点某手跳转回棋盘。每页显示 8 手。
- 五档评价是 HMGO 按 KataGo 数据计算的启发式结果。以行棋方为准，胜率损失达到 12 个百分点或损失 5 目为臭棋，达到 5 个百分点或损失 2 目为俗手。胜率损失不超过 1.5 个百分点且损失不超过 0.75 目为好手，其中命中首选且领先次选至少 5 个百分点的标为神之一手，首选和次选均需至少两次访问。其余为普通手。
- 只有前后局面各至少 8 次访问的落子参与比例计算。停着和待评手不计入分母。问题手曲线阈值独立设置。增加访问量后评级可能变化。
- 音效取自 [Sabaki](https://github.com/SabakiHQ/Sabaki) 的 data 目录，MIT 许可随素材保存在 entry/src/main/resources/rawfile/sounds/LICENSE.txt。

## 编译与运行

用 DevEco Studio 打开本目录，等待工程同步。实测使用本机 HarmonyOS 26.0.0 SDK，最低兼容 API 12。工程包含 ARM64 真机与 x86_64 模拟器两种 ABI。C++ 源码、Eigen 头文件和两套模型都在工程里。

1. 首次运行可在 File → Project Structure → Signing Configs 为自己的设备配置签名。包名为 com.hmgo.analysis。
2. 选中 entry 和设备，点击 Run。首次编译 C++ 较耗时。
3. 本机也可在工程目录用 PowerShell 执行下列命令生成未签名包。脚本使用默认 DevEco 安装路径。

~~~powershell
powershell.exe -ExecutionPolicy Bypass -File .\build.ps1
powershell.exe -ExecutionPolicy Bypass -File .\tests\check-hap.ps1
~~~

未签名产物位于 entry/build/default/outputs/default/entry-default-unsigned.hap。已配置调试签名的本机工程还会生成 entry-default-signed.hap。源码压缩包不包含本机签名设置。未签名包不能直接作为真机安装包使用。工程没有复制任何其他项目的证书或密钥。

## 首页与棋具

启动后进入首页。打开棋谱可选择本地 SGF，新建棋谱可填写双方姓名并选择路数与贴目。继续复盘会回到最近一盘的当前手。应用只保留最近一盘，切换棋谱前请先导出。首页不启动分析。

首页和复盘页右上角可打开设置。仅设置页可更换主题，棋具栏可左右滑动。点完成或系统返回后保存选项。API 26 且支持沉浸材质的设备会使用 ArkUI ImmersiveMaterial，按钮另有高光和半透明底层。

七套贴图来自 [Sabaki 主题目录](https://github.com/SabakiHQ/Sabaki/blob/v0.60.2/docs/guides/theme-directory.md) 所列的两个主题库。蛤碁石、云子、青玉、古韵分别采用 [Bill Hails](https://github.com/billhails/SabakiThemes) 的 Shell & Slate、Yunzi、Jade、Antique 贴图。纸纹、榧木、暮色使用 [RobertChrist 的 Subtle](https://github.com/RobertChrist/Sabaki-Subtle-Theme) Paper、Kaya、Dark，三套共用原主题的黑白子。贴图和两份许可文件在 entry/src/main/resources/rawfile/skins 内。棋盘网格、首页、棋子投影和操作界面由 HMGO 绘制。

## 复盘

- 点棋盘落子。上手后在别处落子会增加分支，回到分叉处可重新选择主线。停着按一次记录一手 pass。
- 首页可新建 9、13、19 路棋局，调整贴目、模型和访问量。按中国规则分析，默认 7.5 目。切换模型或贴目会清空旧评估。
- 默认快速 B6，每个局面最多 128 次访问，达到上限后停止。深入 B10 更耗时。切换局面取消旧搜索，进入后台暂停计算。首次会把权重复制到应用私有目录，需预留约 42 MB 额外空间。
- 候选点显示四舍五入的胜率百分比，表格精确到一位小数。按 KataGo 推荐顺序由深到浅，首选带浅色描边。候选胜率默认黑方视角，可改为行棋方，走势和局面总览固定为黑方视角。点表格行预览变化，点“试下首手”加入棋谱。设置可选 1、3、5、8 个候选上限与 4、8、12、16 手变化长度。形势方块表示归属估计，不代表终局数子结果。
- 导入 UTF-8 SGF 后从开局开始。全盘分析沿当前选中的分支逐局面计算，默认每个局面至少 16 次访问，可改为 8、32 或 64 次。点击曲线或问题手可跳转。问题手按行棋一方损失的胜率排序，默认列出降幅至少 5 个百分点的前 8 手，可改为 3、10 或 15 个百分点。建议对波动大的局面增加访问量复核。
- 自动保存每盘的局面、分支、注释、模型、访问量及已有评估。导出 SGF 保存棋谱和注释，不包含引擎统计。更换棋谱前可先导出。

## 支持范围

优先读取 UTF-8，支持带 BOM 的 UTF-16，并尝试兼容 GB18030 等旧编码。支持 SGF 的首盘、落子、停着、根节点 AB/AW 单点摆子、PL、贴目、双方姓名、结果、注释及变化树。兼容野狐中国规则 KM[375]。导入上限 4 MB、5000 节点。不支持中途摆子、压缩坐标范围，导出不会原样保留未知属性、标记或原始规则。建议保留原谱。未实现野狐昵称在线抓谱、GPU/NPU 加速、外部引擎管理和多引擎并行。

## 验证

Node.js 24 执行 node tests/record.mjs 用模拟文件描述符验证分块读取、编码与错误处理。执行 node tests/review.mjs 检查五档评价、统计和跳转目标。执行 node tests/markers.mjs 检查候选点绘制、深浅、对比度与视角。执行 node tests/game.mjs，可追加一个或多个 SGF 文件路径进行往返检查。tests/check-hap.ps1 核验包中 ArkTS 字节码、两种 ABI 的库和两个模型的 SHA-256。C++ 桥接代码包含 HOST_TEST 条件入口，便于在 Linux 主机向同一个 Engine 传入逐行 JSON 测试。

本次在 Windows 完成鸿蒙 HAP 编译，在 WSL 用同源 C++ 引擎测试了两套权重、三种棋盘尺寸、7 盘棋的 21 个抽样局面，以及一盘 94 手棋的全部 95 个局面。已在 Mate 70 Pro 上验证首页、棋盘、续盘和本地分析。未对所有机型、每套主题的交互、文件选择和持续运行功耗做全面测试。

## 源码与权重来源

- 功能参考 [LizzieYzy Next](https://github.com/wimi321/lizzieyzy-next)。本项目单独编写 ArkUI 界面、棋谱模块与原生桥接。
- [KataGo](https://github.com/lightvector/KataGo/tree/3bb29ccc40c0d3126bd65881a200c3f2d0aa97e9) 的 C++ 源码子集位于 entry/src/main/cpp/kata，许可、贡献者和随附依赖声明保留在目录内。Eigen 3.4.0 来自 Debian 上游源码包，许可见 eigen-3.4.0/COPYING.*。
- quick.bin.gz 来自该版本 KataGo 的 cpp/tests/models/g170-b6c96-s175395328-d26788732.bin.gz。net.bin.gz 与 [KataGo v1.17.1](https://github.com/lightvector/KataGo/releases/tag/v1.17.1) 的 b10c384h6nbttflrs.bin.gz SHA-256 一致。





## 1.0

支持保存多盘复盘记录，首页左滑可置顶或删除。棋盘标出实战下一手，AI 候选点以同色不同透明度显示。设置支持三种坐标格式、主题色、亮色、暗色及跟随系统。手数、形势和实时分析开关集中在棋谱页。首次使用需阅读并同意隐私政策。
