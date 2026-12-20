<img width="2243" height="701" alt="a_detailed_anime_style_banner_wide_cinematic_digi" src="https://github.com/user-attachments/assets/d2a57c38-53f4-43b6-a78d-5fb63b629ca8" />

# hyprsimple

Minimalist and aesthetically pleasing Hyprland dotfiles for Arch Linux. Just the essential utilities for everyday use, with a clean and beautiful look and feel. Nothing fancy.

**Documentation: [rizukirr.github.io/hyprsimple-web](https://rizukirr.github.io/hyprsimple-web/)**

The website has everything else: [installing](https://rizukirr.github.io/hyprsimple-web/docs/install), [updating](https://rizukirr.github.io/hyprsimple-web/docs/update), [every keybinding](https://rizukirr.github.io/hyprsimple-web/keys), [the scripts](https://rizukirr.github.io/hyprsimple-web/docs/scripts), [making a theme](https://rizukirr.github.io/hyprsimple-web/docs/theming), [plugins](https://rizukirr.github.io/hyprsimple-web/docs/plugins) and [the FAQ](https://rizukirr.github.io/hyprsimple-web/docs/faq). You can also try every theme there.

https://github.com/user-attachments/assets/4ea8e00c-2346-4a55-a725-0c8e77bfcc81

## Install

```bash
git clone https://github.com/rizukirr/hyprsimple.git
cd hyprsimple
./install.sh
```

The install asks for your sudo password once, at the start, and then runs to the end without stopping. `./install.sh --interactive` puts every confirmation back. Read [the install guide](https://rizukirr.github.io/hyprsimple-web/docs/install) first if you are coming from another desktop.

To update an install, run `hyprsimple-update`. It never overwrites your `~/.config`.

## Problems

Run `hyprsimple-debug` and attach the link it gives you to an [issue](https://github.com/rizukirr/hyprsimple/issues). Many problems already have an answer in [the FAQ](https://rizukirr.github.io/hyprsimple-web/docs/faq).

## AI agents

```bash
npx skills add rizukirr/hyprsimple -g
```

This teaches Claude Code, Codex and other coding agents how hyprsimple works, so they can [fix your setup, write a plugin or contribute a change](https://rizukirr.github.io/hyprsimple-web/docs/agents).

## License

MIT
