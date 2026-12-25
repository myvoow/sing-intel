[Français](README.md) | [English](README.en.md) | [简体中文](README.cn.md) | [Русский](README.ru.md)

# sing-intel

> Раз ты здесь, тебе, скорее всего, будет интересен и [automix-intel](https://github.com/myvoow/automix-intel): он включает AutoMix из Apple Music на Mac с Intel.

Apple Music Sing на Mac с Intel: убавь голос в песне и пой вместо исполнителя.

![Как выглядит ползунок sing-intel](docs/sing.png)

Apple не предлагает Sing ни на одном Mac, хотя сам движок в macOS есть. sing-intel включает его в Музыке и добавляет ползунок, не трогая систему. Голос отделяет модель, на которой в macOS работает «Изоляция голоса». Звук обрабатывается прямо на твоём Mac.

## Требования

- Mac с Intel, macOS 26 или новее
- Xcode Command Line Tools 26 или новее (`xcode-select --install`)
- Отключённый AMFI (`amfi_get_out_of_my_way=1`). **Это снижает безопасность macOS.**

## Использование

```bash
git clone https://github.com/myvoow/sing-intel.git
cd sing-intel
./sing-intel.sh              # устанавливает и запускает Музыку
./sing-intel.sh --no-launch  # только устанавливает
./sing-intel.sh uninstall    # удаляет всё
```

После этого всегда открывай Музыку через «Music (Sing)». Если установлен automix-intel, он загрузится вместе с Sing.

Потяни ползунок вниз, чтобы убавить голос. Щелчок по нему переключает между обычным голосом и последней настройкой, а ⌃⌥S его скрывает. Даже в самом низу голос остаётся чуть слышен.

Sing работает только с AAC. Если ты слушаешь в Lossless или Dolby Atmos, Музыка переходит на AAC, пока голос убавлен. Текущую песню при этом нужно включить заново.

В режиме энергосбережения Sing продолжает работать, хотя обычно Apple его там отключает.

Проверено со стримингом на 13-дюймовом MacBook Pro 2017 года с macOS 26.7.5. Переходы AutoMix с убавленным голосом пока не проверены. sing-intel использует закрытые функции Apple, поэтому обновление macOS может всё сломать.
