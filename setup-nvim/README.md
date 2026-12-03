# Setup MY nvim
This document helps you setup my nvim, both executable and configs.

I use nvim with lazyvim plugins. First, you want to add the nvim binary
to your PATH.

```bash
mkdir -p ~/.local/bin
echo >> ~/.bashrc
echo 'export PATH="$PATH:~/.local/bin"' >> ~/.bashrc
cp -r nvim-source/ ~/.local/bin/
ln -s ~/.local/bin/nvim-source/bin/nvim ~/.local/bin/nvim
source ~/.bashrc
```

Then, you want to create
```
    ~/.local/share/nvim/
```
and
```
    ~/.config/nvim
    ├── init.lua
    ├── lazy-lock.json
    └── lua
        ├── core
        │   └── lazy.lua
        └── plugins
            └── tokyonight.lua
```

The rest of the configs are in `init.lua` and `lua/core`, `lua/plugins`.
Use
```bash
cp nvim-config/ -r ~/.config/nvim
```

X. L.
2026/12/3 0:14

Note: for old machines, official binaries might not work. Building from source
might help.

X. L.
2026/12/3 17:41

