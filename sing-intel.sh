#!/bin/bash
# sing-intel.sh: enables Apple Music Sing on Intel Macs (macOS 26 or later).
#
#   ./sing-intel.sh              installs (or updates), then (re)launches Music
#   ./sing-intel.sh --no-launch  installs only, leaves Music alone if it is open
#   ./sing-intel.sh uninstall    removes everything (quits Music)
#
# You need: an Intel Mac, macOS 26 or later, Xcode Command Line Tools 26 or later, and AMFI
# disabled (boot-arg amfi_get_out_of_my_way=1, as on most OpenCore Hackintoshes).
# Nothing is changed on the system volume. Music is only modified when opened with the launcher.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SUPPORT="$HOME/Library/Application Support/SingIntel"
DYLIB="$SUPPORT/Sing.dylib"
APP="$HOME/Applications/Music (Sing).app"
MUSIC=/System/Applications/Music.app

# Every message exists in English, French, Chinese and Russian, picked from the Mac's language.
UI=$(defaults read -g AppleLanguages 2>/dev/null | sed -n 2p | tr -d ' ",' || true)
t() { case "$UI" in fr*) echo "$2" ;; zh*) echo "$3" ;; ru*) echo "$4" ;; *) echo "$1" ;; esac; }
say()  { printf '\033[1m==>\033[0m %s\n' "$(t "$@")"; }
warn() { printf '\033[33m!\033[0m %s\n' "$(t "$@")" >&2; }
die()  { printf '\033[31mx\033[0m %s\n' "$(t "$@")" >&2; exit 1; }

# Quits Music cleanly and waits 10 seconds at most.
quit_music() {
  pgrep -xq Music || return 0
  osascript -e 'tell application "Music" to quit' >/dev/null 2>&1 || true
  for _ in $(seq 1 40); do pgrep -xq Music || return 0; sleep 0.25; done
  die "Music did not quit. Quit it by hand, then run this script again." \
      "Musique ne s'est pas fermée. Quitte-la à la main, puis relance ce script." \
      "“音乐”没有退出。请手动退出，然后重新运行此脚本。" \
      "Музыка не закрылась. Закрой её вручную и запусти скрипт снова."
}

case "${1:-}" in
  ""|--no-launch) ;;
  uninstall)
    quit_music
    rm -rf "$SUPPORT" "$APP"
    say "Removed. Music will open normally." "Enlevé. Musique s'ouvrira normalement." "已移除。“音乐”将正常打开。" "Удалено. Музыка будет открываться как обычно."
    exit 0 ;;
  *) die "Unknown option: $1" "Option inconnue : $1" "未知选项：$1" "Неизвестный параметр: $1" ;;
esac

# --- checks -----------------------------------------------------------------
[[ "$(uname -m)" == "x86_64" ]] || die "sing-intel only works on Intel Macs." "sing-intel ne marche que sur les Mac Intel." "sing-intel 仅支持 Intel Mac。" "sing-intel работает только на Mac с Intel."
[[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ]] || die "sing-intel requires macOS 26 or later." "sing-intel demande macOS 26 ou plus." "sing-intel 需要 macOS 26 或更高版本。" "Для sing-intel нужна macOS 26 или новее."
xcode-select -p >/dev/null 2>&1 || die "Install Apple's tools first: xcode-select --install" "Installe d'abord les outils Apple : xcode-select --install" "请先安装 Apple 命令行工具：xcode-select --install" "Сначала установи инструменты Apple: xcode-select --install"
if ! sysctl -n kern.bootargs 2>/dev/null | grep -Eq 'amfi_get_out_of_my_way=(1|0x1)|amfi=0x80'; then
  warn "AMFI does not look disabled: macOS will probably refuse to load Sing into Music." \
       "AMFI n'a pas l'air désactivé : macOS refusera sans doute de charger Sing dans Musique." \
       "AMFI 似乎没有关闭：macOS 很可能会拒绝将 Sing 加载到“音乐”中。" \
       "Похоже, AMFI не отключён: macOS, скорее всего, не даст загрузить Sing в Музыку."
fi

# --- build ------------------------------------------------------------------
say "Building Sing.dylib" "Compilation de Sing.dylib" "正在编译 Sing.dylib" "Сборка Sing.dylib"
mkdir -p "$SUPPORT"
clang -arch x86_64 -dynamiclib -undefined dynamic_lookup -O2 -Wall -Wno-deprecated-declarations -fobjc-arc -mmacosx-version-min=26.0 \
  -framework AppKit -framework QuartzCore -framework AVFoundation -framework MediaToolbox -framework CoreMedia \
  "$HERE"/src/*.m -o "$DYLIB.new"
codesign -f -s - "$DYLIB.new" 2>/dev/null
mv -f "$DYLIB.new" "$DYLIB"   # swapped in one step, safe even if Music is using the old one

# --- "Music (Sing)" launcher --------------------------------------------------
say "Creating the launcher: $APP" "Création du lanceur : $APP" "正在创建启动器：$APP" "Создание лаунчера: $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
{
  echo '#!/bin/bash'
  printf 'ASK=%q\nNO=%q\nYES=%q\n' \
    "$(t "Music is open without Sing. Restart it?" "Musique est ouverte sans Sing. La redémarrer ?" "“音乐”已打开，但未加载 Sing。要重新启动吗？" "Музыка открыта без Sing. Перезапустить её?")" \
    "$(t "Not now" "Pas maintenant" "暂不" "Не сейчас")" "$(t "Restart" "Redémarrer" "重新启动" "Перезапустить")"
  cat <<'SH'
# Opens Music with Sing, and with AutoMix too if automix-intel is installed.
LIBS="$HOME/Library/Application Support/SingIntel/Sing.dylib"
AUTOMIX="$HOME/Library/Application Support/AutoMixEnabler/AutoMixEnabler.dylib"
[[ -f "$AUTOMIX" ]] && LIBS="$AUTOMIX:$LIBS"
PID=$(pgrep -x Music | head -1)
if [[ -n "$PID" ]]; then
  if lsof -p "$PID" 2>/dev/null | grep -q '/Sing\.dylib'; then open -a Music; exit 0; fi
  ANSWER=$(osascript - "$ASK" "$NO" "$YES" 2>/dev/null <<'AS'
on run {theQuestion, theNo, theYes}
  return button returned of (display dialog theQuestion buttons {theNo, theYes} default button theYes with title "Music (Sing)")
end run
AS
)
  [[ "$ANSWER" == "$YES" ]] || { open -a Music; exit 0; }
  osascript -e 'tell application "Music" to quit' >/dev/null 2>&1
  for _ in $(seq 1 40); do pgrep -xq Music || break; sleep 0.25; done
fi
exec /usr/bin/open -a Music --env "DYLD_INSERT_LIBRARIES=$LIBS"
SH
} > "$APP/Contents/MacOS/launcher"
chmod +x "$APP/Contents/MacOS/launcher"
cp "$MUSIC/Contents/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null || true
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.singintel.launcher</string>
  <key>CFBundleName</key><string>Music (Sing)</string>
  <key>CFBundleExecutable</key><string>launcher</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign -f -s - "$APP" 2>/dev/null

# --- launch and check -----------------------------------------------------------
if [[ "${1:-}" == "--no-launch" ]]; then
  say "Installed. Quit Music when you want, then open \"Music (Sing)\"." "Installé. Quitte Musique quand tu veux, puis ouvre « Music (Sing) »." "已安装。随时退出“音乐”，然后打开“Music (Sing)”。" "Установлено. Закрой Музыку, когда захочешь, и открой «Music (Sing)»."
  exit 0
fi
if pgrep -xq Music; then
  read -r -p "$(t "Music is open and must restart. Restart it now? [Y/n]" "Musique est ouverte et doit redémarrer. La redémarrer maintenant ? [O/n]" "“音乐”已打开，需要重新启动。现在重新启动吗？[Y/n]" "Музыка открыта, её нужно перезапустить. Перезапустить сейчас? [Y/n]") " REPLY </dev/tty || REPLY=n
  if [[ "$REPLY" =~ ^[Nn] ]]; then say "Done. Quit Music, then open \"Music (Sing)\"." "Terminé. Quitte Musique, puis ouvre « Music (Sing) »." "完成。请退出“音乐”，然后打开“Music (Sing)”。" "Готово. Закрой Музыку и открой «Music (Sing)»."; exit 0; fi
  quit_music
fi
say "Opening Music" "Ouverture de Musique" "正在打开“音乐”" "Открываю Музыку"
open "$APP"
# Sing writes "controller: MPCWhiskyController" in the macOS log once it is in place.
for _ in 1 2 3 4 5; do
  sleep 3
  if /usr/bin/log show --last 30s --predicate 'subsystem == "dev.singintel"' 2>/dev/null | grep -q "controller: MPC"; then
    say "Sing is on. Always open Music with \"Music (Sing)\"." "Sing est activé. Ouvre toujours Musique avec « Music (Sing) »." "Sing 已启用。请始终通过“Music (Sing)”打开“音乐”。" "Sing включён. Всегда открывай Музыку через «Music (Sing)»."
    exit 0
  fi
done
die "Music opened without Sing. AMFI is probably still on: see the top of this script." "Musique s'est ouverte sans Sing. AMFI bloque sans doute encore : lis le haut de ce script." "“音乐”已打开，但 Sing 未加载。很可能 AMFI 仍未关闭：请看脚本开头的说明。" "Музыка открылась без Sing. Скорее всего, AMFI всё ещё включён: смотри начало скрипта."
