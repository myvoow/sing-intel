[Français](README.md) | [English](README.en.md) | [简体中文](README.cn.md) | [Русский](README.ru.md)

# sing-intel

> If you're here, you'll probably be interested in [automix-intel](https://github.com/myvoow/automix-intel), which enables Apple Music's AutoMix on Intel Macs.

Apple Music Sing on Intel Macs: turn the vocals down and sing the song yourself.

![Preview of the sing-intel slider](docs/sing.png)

Apple doesn't offer Sing on any Mac, but its engine does ship with macOS. sing-intel unlocks it in Music and adds the slider, without touching the system. To separate the vocals, it uses the model behind macOS's Voice Isolation. The audio is processed on your Mac.

## Requirements

- Intel Mac, macOS 26 or later
- Xcode Command Line Tools 26 or later (`xcode-select --install`)
- AMFI disabled (`amfi_get_out_of_my_way=1`). **This lowers macOS security.**

## Usage

```bash
git clone https://github.com/myvoow/sing-intel.git
cd sing-intel
./sing-intel.sh              # installs and launches Music
./sing-intel.sh --no-launch  # installs only
./sing-intel.sh uninstall    # removes everything
```

From now on, always open Music with "Music (Sing)". It loads automix-intel too if you have it.

Drag the slider down to lower the vocals. Click it to switch between normal vocals and your last setting, and press ⌃⌥S to hide it. Even at the bottom, you can still hear the vocals faintly.

Sing only works with AAC. If you listen in Lossless or Dolby Atmos, Music switches to AAC while the vocals are lowered; you just have to play the current song again.

Sing keeps running in Low Power Mode, where Apple would normally turn it off.

Tested with streamed songs on a 13-inch 2017 MacBook Pro with macOS 26.7.5. I haven't checked AutoMix transitions with the vocals lowered yet. sing-intel uses private Apple functions, so a macOS update may break it.
