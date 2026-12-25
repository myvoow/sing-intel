[Français](README.md) | [English](README.en.md) | [简体中文](README.cn.md) | [Русский](README.ru.md)

# sing-intel

> 如果你来到这里，你可能也会对 [automix-intel](https://github.com/myvoow/automix-intel) 感兴趣：在 Intel Mac 上启用 Apple Music 的 AutoMix。

在 Intel Mac 上使用 Apple Music Sing：调低歌曲的人声，自己来唱。

![sing-intel 滑块预览](docs/sing.png)

Apple 没有在任何 Mac 上提供 Sing，但 macOS 里其实带有它的引擎。sing-intel 会在“音乐”中启用这个引擎并加上滑块，不会修改系统文件。分离人声用的是 macOS“语音突显”功能的模型，声音就在你的 Mac 上处理。

## 系统要求

- Intel Mac，macOS 26 或更高版本
- Xcode Command Line Tools 26 或更高版本（`xcode-select --install`）
- 关闭 AMFI（`amfi_get_out_of_my_way=1`）。**这会降低 macOS 的安全性。**

## 使用方法

```bash
git clone https://github.com/myvoow/sing-intel.git
cd sing-intel
./sing-intel.sh              # 安装并打开“音乐”
./sing-intel.sh --no-launch  # 仅安装
./sing-intel.sh uninstall    # 全部移除
```

之后请始终通过“Music (Sing)”打开“音乐”。如果装了 automix-intel，它也会一起加载。

向下拖动滑块可以调低人声。点一下滑块，可以在正常人声和上次的设置之间切换；按 ⌃⌥S 可以隐藏滑块。即使拖到最低，也还能听到一点人声。

Sing 只支持 AAC。如果你用无损或杜比全景声听歌，调低人声期间“音乐”会改用 AAC，正在播放的歌需要重新播放一次。

在低电量模式下 Sing 也会继续运行，而 Apple 原本会在这时将它关闭。

已在 2017 款 13 英寸 MacBook Pro（macOS 26.7.5）上用流媒体歌曲测试，还没测过调低人声时的 AutoMix 过渡。sing-intel 使用了 Apple 的私有函数，macOS 更新后可能会失效。
