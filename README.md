[Français](README.md) | [English](README.en.md) | [简体中文](README.cn.md) | [Русский](README.ru.md)

# sing-intel

> Si tu es ici, tu seras probablement intéressé par [automix-intel](https://github.com/myvoow/automix-intel), pour activer AutoMix d'Apple Music sur Mac Intel.

Apple Music Sing sur les Mac Intel : baisse la voix d'un morceau et chante à sa place.

![Aperçu du curseur de sing-intel](docs/sing.png)

Apple ne propose Sing sur aucun Mac, mais son moteur est bien là dans macOS. sing-intel le débloque dans Musique et ajoute le curseur, sans toucher au système. Pour séparer la voix, il utilise le modèle « Isolement de la voix » de macOS. Le son est traité sur le Mac.

## Il faut

- Mac Intel, macOS 26 ou plus
- Xcode Command Line Tools 26 ou plus (`xcode-select --install`)
- AMFI désactivé (`amfi_get_out_of_my_way=1`). **Ça baisse la sécurité de macOS.**

## Utilisation

```bash
git clone https://github.com/myvoow/sing-intel.git
cd sing-intel
./sing-intel.sh              # installe et lance Musique
./sing-intel.sh --no-launch  # installe seulement
./sing-intel.sh uninstall    # enlève tout
```

Ensuite, ouvre toujours Musique avec « Music (Sing) ». Si automix-intel est installé, il se charge aussi.

Descends le curseur pour baisser la voix. Un clic dessus alterne entre la voix normale et ton dernier réglage, et ⌃⌥S cache le curseur. Même tout en bas, il reste un léger fond de voix.

Sing ne marche qu'en AAC. Si tu écoutes en Lossless ou en Dolby Atmos, Musique passe en AAC tant que la voix est baissée ; il faut juste relancer le morceau en cours.

Sing continue de tourner en mode économie d'énergie, alors qu'Apple l'y coupe normalement.

Testé en streaming sur un MacBook Pro 13 pouces 2017 avec macOS 26.7.5. Je n'ai pas encore vérifié les mélanges AutoMix avec la voix baissée. sing-intel utilise des fonctions privées d'Apple : une mise à jour de macOS peut le casser.
