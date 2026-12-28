# 星际2素材查看器

基于本地《星际争霸2》客户端（国服 5.0.17 / build 98370）的素材浏览器：浏览单位数据、3D 模型与动画、队伍颜色、中文配音，并可导出当前单位素材。

- **图形界面**：Godot 4.7.2（GL Compatibility）
- **素材抽取**：Node.js + CascLib（`@jamiephan/casclib`），按需从 CASC 读取，不修改客户端
- **模型转换**：`m3-to-glb`（m3/m3a → glb，含骨骼、动画、贴图）+ `texconv`（DDS → PNG）
- **目录生成**：解析各 mod 的 GameData XML（UnitData / ActorData / ModelData / ButtonData / SoundData / WeaponData / EffectData / AbilData / GameStrings）

## 下载

- **Release**：<https://github.com/Kudos-Cai/sc2-asset-viewer/releases> —— 下载 `sc2-asset-viewer-v1.0.3-win64.zip`，解压后双击 `星际2素材查看器.exe`。
- 压缩包不含任何游戏素材；需要本地已安装《星际争霸2》客户端，首次启动会自动扫描生成目录与图标（约 1–2 分钟）。

## 直接运行

双击：

```
build\星际2素材查看器.exe
```

`build` 目录是完整可运行目录，必须与 `helper`、`data` 文件夹放在一起（`cache` 会自动生成）：

```
build/
  星际2素材查看器.exe   Godot 导出的主程序（内嵌 PCK）
  helper/               Node 运行时、CascLib、m3-to-glb、texconv 与抽取脚本
  data/                 catalog.json 与预转换的单位/技能图标
  cache/                按需生成的模型/贴图/语音缓存（可删除）
```

首次启动会自动检测 `D:\星际争霸2\StarCraft II` 等常见路径；如果找不到，点右上角 **设置** 选择包含 `.build.info` 的 `StarCraft II` 文件夹。

## 功能

- **六个档案**：对战 / 自由之翼 / 虫群之心 / 虚空之遗 / 诺娃 / 合作，各自按 SC2 的 mod 依赖顺序合并数据，同名单位在不同档案里的数值各自独立。
- **单位列表**：种族、类别、合作指挥官筛选 + 中英文/ID 搜索；列表 / 图标网格两种视图。合作档案按 ID 前缀和共享单位名单把单位归到 15 位指挥官（霍纳与汉 23 个单位，包括 HH 前缀的怨灵/维京/大和/渡鸦/恶火/恶蝠/寡妇雷/战狼/收割者与帝国星港等）；共享基础单位可以同时属于多个指挥官。
- **命令卡**：按 UnitData 的 `CardLayouts` 还原 3×5 命令卡，展示每个格子的按钮图标（移动/停止/攻击/技能/建造/升级等），悬停显示按钮名、提示与命令 ID。带 `Submenu` 的按钮（例如 SCV 的“建造”“高级建造”）可以直接点击进入子面板，里面有可建造的建筑和“取消/返回”；根面板和子面板都保持 3×5 布局。
- **动态头像**：命令卡网格左侧是与游戏 HUD 相同的方形头像框，实时渲染单位的肖像模型（`PortraitModel`，如陆战队员的头盔特写、战列巡洋舰的舰长）并循环播放待机动画；机位、朝向与视野直接取自肖像 M3 自带的 `CameraPortrait` 相机，随队伍色开关/色板联动。建筑也有头像：人族建筑显示副官（`AdjutantPortrait`）、星灵建筑显示执行官（`ExecutorPortrait`）、异虫建筑显示虫族建筑通用头像（`ZergBuildingEx2_Portrait`）。没有独立肖像的单位（埋地/升空等状态、平民车辆等占位肖像、剧情模式背景板）不显示头像框，只保留命令卡。
- **命令卡联动动画**：点击命令按钮直接在 3D 预览播放对应动作——“移动/巡逻”播放行走动画，“停止/原地防御”停下回到待机，“攻击”播放攻击动画并依次连播全部开火变体（如 Attack → Attack 01 → Attack Superior → Attack Inferior），“使用强化剂”“充能”等技能按钮播放对应技能/施法动画（优先技能同名动画，其次 Spell / Cast 系列）；动画下拉框会同步到当前播放的片段。
- **属性面板**：生命、护盾、能量、护甲、移速、视野、半径、补给、造价、训练/建造时间、属性标签、移动类型；武器（伤害、射程、周期、DPS、目标）；技能名称与图标。
- **武器/技能模型**：从 `CActorAction` 的 Launch/Missile/Impact 模型字段、`CEffect*` 效果链和 `CAbilMorph` 变形目标中解析关联模型，在武器/技能下方列出模型名与 `.m3` 文件名；点“预览”会把该导弹/枪口火焰/命中特效/变形目标模型加载到 3D 视口，并有“返回单位”按钮。
- **变形动画**：坦克的攻城模式、维京的机甲/战机模式、恶火/恶蝠等 Morph 卡按钮会加载对应的专属变形模型（如 `SiegeTankMorph.m3`、`VikingMorph.m3`），并播放 `Morph Start_full` / `Morph End_full`。
- **死亡动画**：从 `CActorUnit` 的 `DeathArray` / `DeathCustoms` 解析各死亡变体的独立模型（机械单位的爆炸死亡如 `SiegeTankDeathEx1.m3`；陆战队员的普通/爆炸/火焰烧死/酸液溶解/撕裂/被吞噬等），在右栏“死亡动画”一节列出，点“预览”加载该死亡模型并播放 `Death` 动画；主模型没有死亡片段时（大多数单位如此），3D 视口下方的“死亡”快捷按钮会自动切换到普通死亡模型。
- **3D 预览**：左键拖拽旋转、滚轮缩放、右键拖拽平移；自动取景。空中单位（UnitData `PlaneArray` 仅含 Air）会悬浮在地面上方并带一块柔和地面投影，不贴地显示。队伍色只作用于 M3 漫反射图层保留 alpha 的材质（`colorChannelSetting != 0`），攻城坦克的履带材质不会被染成队伍色；履带等图层带 `uvOffset` 轨道的模型在播放对应动画（如坦克 Walk / 转向）时贴图按 M3 轨道速度滚动，履带会跟着动。反照率/自发光贴图在着色器里显式做 sRGB→线性解码（Compatibility 渲染器下运行时加载的 ImageTexture 不会按 `source_color` 提示自动转换），避免虫族等贴图整体发白过亮。基础法线贴图在抽取时从 SC2 的 DXT5nm 打包（X 在 alpha、Y 在 green）还原为标准 RGB 切线空间法线，光照凹凸正确。
- **动画**：读取 m3 + `.m3a` 的全部动画；待机/移动/攻击/施法/死亡/胜利/舞蹈快捷按钮，完整下拉列表，暂停、循环、0.25×–2× 速度。导入 glb 后会按原 M3 `SEQS` 的 interval 裁剪每个片段的长度，修正了导出器把关键帧尾部算进片段导致“移动/攻击动画又慢又怪”的问题（例如陆战队员 Walk 0.667 秒、Attack 1.0 秒、Stand 2.667 秒）。蒙皮改用 M3 自带的 `absoluteInverseBoneRestPositions` 作为逆绑定矩阵（m3-to-glb 原本按骨骼初始值现算，和实际绑定姿势不一致，会让陆战队员等模型驼背、姿势扭曲）。
- **队伍颜色**：SC2 原版 14 色色板 + 开关。按 SC2 规则用漫反射贴图的 alpha 通道作遮罩，`mix(队伍色, 贴图颜色, alpha)`；同时优先使用干净的 `<模型>_diffuse.dds` 覆盖模型自带的血迹/死亡贴图。
- **配音试听**：按 Ready / What / Yes / Help / Pissed / Attack / Death 分组，单条播放与“全部播放”，音量调节。IMA ADPCM 格式的死亡音效会自动解码为 PCM WAV。
- **按需缓存**：进入单位时才从 CASC 抽取 m3 / m3a / DDS / ogg，首次约 1–3 秒，之后秒开；缓存按客户端 build 号和缓存格式版本（`CACHE_VERSION`，当前 v12）隔离，客户端更新或抽取格式变化后自动失效。
- **导出当前单位**：把 glb、贴图、ogg/wav 语音、图标和 `info.txt` 复制到指定目录，文件夹按“单位 ID_中文名”命名（如 `Marine_陆战队员`）。有多材质、没有基础贴图覆盖的模型（坦克、恶火、雷神等）会把 glb 内嵌贴图按 `material_N_basecolor/normal/emissive.png` 拆到 `textures/`，不会出现空目录。
- **刷新目录**：客户端更新后可在设置/顶栏重新扫描 GameData 并重转图标。

## 数据范围

当前客户端扫描结果（`catalog.json`）：

| 档案 | 可显示单位数 |
|---|---:|
| 对战 | 221 |
| 自由之翼 | 296 |
| 虫群之心 | 495 |
| 虚空之遗 | 639 |
| 诺娃 | 676 |
| 合作 | 813 |
| 去重合计 | 3140 |

收录规则：`ObjectType:Unit` 的单位与带造价类别的 `ObjectType:Structure` 建筑，有生命值且能解析到真实 `.m3` 模型；排除喷漆/装饰（`LoadOutSpray`）、观战机器人、工具单位、无造价的地图桥梁/场景物件等内部条目。按约定不包含 WC3 重制内容与每关地图内 `unitdata.xml` 的剧情专属变体。

## 从源码运行 / 重新构建

仓库只包含源码；以下内容不随仓库提交，需要自行准备或运行时生成：

- `helper/node_modules/`：在 `helper/` 下执行 `npm install`（依赖 `saxes`、`@jamiephan/casclib`、`mdx-m3-viewer`）。
- `helper/node.exe`：自备 Windows 版 Node.js（放到 `helper/node.exe`，或把 `helper/helper.js` 的调用改成系统 `node`）。
- `helper/bin/m3-to-glb.exe`：从 <https://github.com/AestroFidelium/m3-to-glb> 的 release 下载后放到 `helper/bin/`。
- `helper/bin/texconv.exe`：从 <https://github.com/microsoft/DirectXTex/releases> 下载（解压出 `texconv.exe`）后放到 `helper/bin/`。
- `data/catalog.json`、`data/icons/`：由本地星际2客户端生成（见下方 `build-catalog` / `build-icons`），或启动程序后在设置里点“刷新目录”。
- `cache/`、`build/`：运行时抽取缓存与导出产物，含游戏素材，不要提交或分发。

开发运行（需要 Godot 4.7.2）：

```
D:\Godot\Godot_v4.7.2-stable_win64.exe --path "D:\GodotGame\星际2素材查看"
```

重新生成目录与图标（也可以直接点程序里的“刷新目录”）：

```
cd helper
.\node.exe helper.js build-catalog "D:\星际争霸2\StarCraft II" "..\data\catalog.json"
.\node.exe helper.js build-icons   "D:\星际争霸2\StarCraft II" "..\data\catalog.json" "..\data\icons"
```

重新导出 exe：

```
D:\Godot\Godot_v4.7.2-stable_win64_console.exe --headless --path "D:\GodotGame\星际2素材查看" ^
  --export-release "Windows Desktop" "D:\GodotGame\星际2素材查看\build\星际2素材查看器.exe"
```

然后把 `helper`、`data` 复制到 `build` 目录。

### 关键文件

- `scripts/main.gd`：全部界面、3D 视口、动画、队伍色 Shader、音频、导出、设置逻辑
- `shaders/teamcolor.gdshader`：SC2 队伍色遮罩着色器
- `helper/helper.js`：CLI 入口（`info` / `build-catalog` / `build-icons` / `extract-unit`）
- `helper/lib/xml.js`：保留 `<?token?>` 处理指令的 SC2 Catalog 解析器
- `helper/lib/catalog.js`：mod 合并、继承、模型/图标/语音/武器解析
- `helper/lib/assets.js`：按需抽取、DDS→PNG（法线贴图还原为标准 RGB 法线）、glb 转换（转换后用 M3 的 `absoluteInverseBoneRestPositions` 重写逆绑定矩阵）、从 M3 提取按材质的队伍色开关与 UV 滚动速度（写入 `result.json` 的 `materials` / `uvScroll`）、IMA ADPCM 解码
- `data/catalog.json`：预生成的六档案目录

## 已知限制

- 只加载单位主模型；武器挂件、护盾、粒子特效、附件模型不会按 ActorData 组装（计划中的 v2）。武器/技能关联模型里含网格的发射特效（如坦克炮口火焰、陆战队员枪口火焰）会按 M3 混合模式以加色/半透明方式渲染；纯粒子的特效（如攻城坦克命中特效，glb 里只有粒子发射器节点）目前无法预览，界面会提示“仅粒子特效”。
- 少量内部变体单位（潜地/残骸/攻城模式切换态、部分合作 NPC）解析不到独立模型，已从列表隐藏；少量单位没有图标，用种族色占位块。
- 部分合作指挥官技能在客户端字符串里就是英文或内部 ID，界面会原样显示（仅做驼峰分词）。
- 泰凯斯、泽拉图在当前客户端的可解析单位表里没有匹配到带模型的专属条目，因此指挥官下拉中暂不出现。
- 训练/建造时间取自 `CAbilTrain` / `CAbilBuild` 的 InfoArray；个别单位可能显示基础/战役数据而非最新平衡值。
- 默认武器射程在数据缺失时按 SC2 默认值 5 显示；`Fake` 假武器会自动回溯到同名真实武器的伤害。
- 首次浏览某个单位需 1–3 秒抽取与转换，期间视口显示“正在提取…”；同一个单位再次打开走缓存。
- 程序运行依赖本地星际2客户端；本工具不附带任何游戏素材，所有素材在运行时从你的客户端读取。

## 版权与免责声明

StarCraft II 的单位、模型、贴图、语音等全部素材版权归 **Blizzard Entertainment（暴雪娱乐）** 所有。

本程序**仅提供本地查看窗口**：不附带、不内置、不分发任何游戏素材，所有素材都在运行时从使用者本地的星际争霸2客户端读取。请勿分发从本程序导出的素材或包含素材的构建。本项目与 Blizzard Entertainment 无任何关联，也未获得其授权或背书。
