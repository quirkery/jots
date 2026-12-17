# 如何发布新版本

每个版本使用 `vX.Y.Z` 标签。首发使用 `v0.0.1`。发布包支持 Apple Silicon 和 macOS 13 及以上，目前使用临时签名并标记为 GitHub 预发布。

## 推送版本标签

同步 `main`，并确认准备发布的改动已提交到该分支。将下面的 `tag` 替换为本次版本，然后推送 `main` 和对应标签。

```sh
tag=v0.0.1
git push -u origin main
git tag -a "$tag" main -m "Jots $tag"
git push origin "refs/tags/$tag"
```

## 验证发布

1. 在 GitHub Actions 查看 `Release Jots` 工作流。它会运行编辑器、输入法、窗口和 WebKit 编辑器回归测试，并验证应用包的版本、架构、签名和资源。应用版本取自标签，构建号取自工作流运行编号。
2. 在 [GitHub Releases](https://github.com/quirkery/jots/releases) 确认预发布包含发布说明、`Jots-X.Y.Z-macos-arm64.zip` 和 `SHA256SUMS.txt`。下载 ZIP 和校验文件后，可运行 `shasum -a 256 -c SHA256SUMS.txt`。
3. 工作流从 GitHub 下载并校验附件后，会更新默认分支的 `Casks/jots.rb`。按 [README](README.md#安装和更新) 验证 Homebrew 安装或升级，确认应用可以启动且便签和设置仍可读写。

## 修复发布失败

发布任务失败时，修复原因后在 GitHub Actions 中重跑。工作流会恢复待发布的草稿，或沿用已经发布的附件继续更新 Cask。需要更换已发布的 ZIP 时，发布一个新的版本标签。

工作流需要 `contents: write` 权限。如果默认分支要求通过 PR 更新 Cask，下载该 Release 的 ZIP 和 `SHA256SUMS.txt` 到仓库根目录，校验后生成 Cask，并通过 PR 提交 `Casks/jots.rb`。

```sh
version=0.0.1
archive="Jots-$version-macos-arm64.zip"
shasum -a 256 -c SHA256SUMS.txt &&
  mkdir -p Casks &&
  bash Source/render-cask.sh "$version" "$(shasum -a 256 "$archive" | cut -d ' ' -f 1)" > Casks/jots.rb
```
