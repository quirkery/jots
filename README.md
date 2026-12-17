# 随手记

原生 macOS 菜单栏 Markdown 便签，本地运行，不依赖服务器。

## 安装和更新

发布包支持 Apple Silicon 和 macOS 13 及以上。从 [GitHub Releases](https://github.com/quirkery/jots/releases) 下载 ZIP，解压后将 `随手记.app` 拖到「应用程序」。首发使用临时签名，macOS 首次打开时可能提示需要在「系统设置 → 隐私与安全性」中确认。

也可以通过 Homebrew 安装和升级。 [Homebrew Tap 文档](https://docs.brew.sh/Taps)

```sh
brew tap quirkery/jots https://github.com/quirkery/jots.git
brew install --cask quirkery/jots/jots

brew update
brew upgrade --cask quirkery/jots/jots
```

安装完成后，如果没有同名 Cask，也可以用短名称升级：

```sh
brew update
brew upgrade --cask jots
```

从手动安装切换到 Homebrew 时，先退出应用，把「应用程序」里的旧应用包移到别处，再执行 Brew 安装。便签和设置保存在应用包之外。

## 启动

打开 `随手记.app`。菜单栏出现便签图标，点击展开，右键打开菜单。默认快捷键为 **Control + Option + 空格**，可在设置中切换另外两种组合。

## 使用

- 单击、拖动可以选择和复制文字；双击在鼠标位置进入原位编辑。输入时自动保存，已完成的 Markdown 格式会在原位渲染。在行内格式末尾按退格，会先删除一个对应的 Markdown 格式符号。按 Esc 或 Command + Enter 完成编辑。
- 在 Markdown 顶层单独写一行 `<!-- jots:card -->` 分隔卡片，或点击「＋ 新分组」。代码块和引用中的标记按所在块处理。已有文件中的 `---` 按 GFM 解释。
- 编辑时可点工具栏的「分隔符」，在光标处插入卡片标记。原位编辑会显示虚线，完成编辑后拆成两张卡片。光标在列表、引用、表格或代码块中时，原位编辑会在整块之后插入。
- 工具栏可快速插入两列表格。点击卡片顶栏可折叠，长按顶栏可拖动排序。折叠状态按文件保存。
- 点击折叠卡片的任意位置即可展开。点击「隐私」后，鼠标移开窗口时会模糊便签内容，移回窗口即显示。隐私开关会记住上次的选择。
- 拖动卡片下边缘可设置固定高度。滚到卡片顶部或底部后，再滚一次才会滚动整个窗口。双击下边缘恢复自动高度。
- 点击卡片右上角的颜色图标，分别设置背景和文字颜色。可选择常用色、拖动 RGB 滑杆，或恢复主题默认色。
- 折叠状态、固定高度和颜色保存在 Markdown 注释中，例如 `<!-- jots:card folded height=240 bg=#F5E5AD fg=#34362F -->`。首张卡片的标签带有 `first`，普通分隔符仍可写作 `<!-- jots:card -->`。把 Markdown 文件复制或同步到另一台电脑后，随手记会读取这些设置。
- 浏览时单击待办框即可勾选或取消，并自动保存。
- 标题栏左上角的红色按钮关闭便签窗口，黄色按钮最小化，绿色按钮进入或退出 macOS 原生全屏。也可以通过菜单栏图标或快捷键重新打开便签。全屏时隐藏便签工具栏，浏览时按 Esc 退出全屏。拖动标题栏或便签工具栏的空白处可移动窗口。
- 开启「置顶」后，便签显示在普通应用窗口上方。关闭后，切换应用时便签保持打开，可以被其他窗口遮挡。
- 设置可选择 UTF-8 Markdown 文件、展开位置、背景颜色和不透明度；退出后记住。
- 初次使用的默认文件位于 `~/Library/Application Support/Suishouji/便签.md`，可从设置打开所在目录。
- 使用 GitHub Flavored Markdown 渲染，支持自动链接、删除线、嵌套列表、任务列表、引用式链接、表格对齐、脚注和图片。编辑状态下支持撤销／重做（Command + Z／Command + Shift + Z），粘贴以纯文本插入。
- 外部文件修改每两秒检查；冲突时将当前编辑另存为同目录的冲突副本，不覆盖外部修改。
- 双击可以原位编辑，也可以直接点击「原文」编辑整份 Markdown，再点击「渲染」返回浏览。原始 HTML 不执行。本地图片可使用便签所在目录内的相对路径，网络图片支持 HTTPS。

## 重新构建

安装 Xcode 或 Apple Command Line Tools 后运行：

```sh
zsh Source/build.sh
```

构建产物位于 `Source/dist/随手记.app`，使用当前 Mac 的架构并采用本机临时签名。发布的预览包面向 Apple Silicon Mac，使用临时签名。

修改 GFM 解析模块后，可运行 `npm --prefix Source/Markdown ci` 和 `npm --prefix Source/Markdown run build`，重新生成随应用打包的本地脚本和依赖许可。

维护者可参阅[如何发布新版本](RELEASE.md)。
