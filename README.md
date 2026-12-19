# fiofio-cavediving

基于真实测绘记录的第一人称洞潜模拟器。这里保存的是 V105 的可编辑 Godot 工程。主洞 Veliko okence 的路线来自测绘，岩壁和气穴按场景生成。第二条路线使用威尔士 Porth yr Ogof 的 Sump 9 摄影测量模型。游戏画面和路线仅供模拟体验。

## 克隆和启动

使用 Git LFS 拉取洞体数据、预计算光照与录像轨迹。以下示例在 Windows PowerShell 中运行，将 Godot 4.7.2 标准版控制台程序加入 PATH，或将 `$godot` 改为它的绝对路径。

```powershell
git lfs install
git clone https://github.com/fiofiogamestudio/fiofio-cavediving.git
Set-Location fiofio-cavediving
git lfs pull
git lfs fsck
$godot = 'Godot_v4.7.2-stable_win64_console.exe'
& $godot --headless --path game --import
& $godot --path game --resolution 1920x1080 -- pov volume deep-start main-line
```

也可以在 Godot 项目管理器导入 `game/project.godot`，按 F5 从菜单运行。使用 Forward+ 渲染器。左键切换手电，右键扫灯，F 切换灯型，WASD 潜游，P 跟绳，H 切换仪表，R 切换引导绳，游戏中 F5 切换运动相机。

## 硬件光追和 Windows 导出

标准照明可直接运行。可选光追需要支持 DXR 1.1 的 Direct3D 12 显卡。安装 Visual Studio 2022 Community 的 C++ 桌面工作负载、Windows SDK 和支持 Shader Model 6.5 的 dxc。其他 VS 安装位置请修改两个构建脚本的 vcvars64.bat 路径。

```powershell
.\rt\build.bat
.\rt\pages.cmd
& $godot --path game --resolution 1920x1080 -- pov volume dxr deep-start main-line cinema ultra
```

构建生成 `rt/BelowLight.exe`、`rt/Veliko.vgp` 和 `rt/Sump9.vgp`。编辑器直接读取该目录。导出前安装与 Godot 版本一致的导出模板。

```powershell
& $godot --headless --path game --export-release Windows
Copy-Item rt/BelowLight.exe,rt/Veliko.vgp,rt/Sump9.vgp -Destination win
```

在 win 目录用 Main-Standard.cmd、Main-DXR.cmd 或 Main-Ultra.cmd 启动。发布时将说明、署名及许可随包保留。

## 一镜到底路线

`replay/Pass.bin` 保存了 2400 帧的连续潜游路线，采样率 30 Hz。可在工程根目录运行以下命令回放。录像脚本 `Dive.gd` 用来生成轨迹，`Gate105.gd` 用来控制离线拍摄。原始影片、测试截图和构建缓存未收录。

```powershell
$pass = (Resolve-Path replay/Pass.bin).Path
& $godot --path game --fixed-fps 30 -- render-clip volume cinema $pass
```

## 数据来源和许可

详见[操作与第三方署名](win/试玩说明.md)、[主洞测绘许可](win/SiCS-CC-BY-4.0.txt)、[Sump 9 模型](win/Sump9.md)和[引擎许可](win/Godot.txt)。各项数据、资源和派生光谱系数按其各自的许可使用。