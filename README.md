# nice_terminal

Scripts para configurar um terminal mais produtivo e visualmente agradável em Linux, com Zsh, Oh My Zsh, FZF, fd, bat, git-delta, eza, tlrc, thefuck, zoxide, plugins de Zsh e integração com `fzf-git.sh`.

## Sistemas suportados

- Arch Linux: `arch.sh`
- openSUSE: `opensuse.sh`
- Distribuições baseadas em `apt` com Homebrew Linux: `setup.sh`

## Uso

Clone o repositório e execute o script correspondente à sua distribuição:

```bash
chmod +x setup.sh arch.sh opensuse.sh
./setup.sh
```

Para Arch Linux:

```bash
chmod +x arch.sh
./arch.sh
```

Para openSUSE:

```bash
chmod +x opensuse.sh
./opensuse.sh
```

## O que é configurado

- Instalação do Zsh e Oh My Zsh
- Zsh como shell padrão
- Alias `ls` usando `eza`
- Alias `cd` usando `zoxide`
- FZF com `fd`, previews com `eza` e `bat`
- Plugins `zsh-autosuggestions` e `zsh-syntax-highlighting`
- Atalhos de histórico no Zsh
- Integração com `thefuck`
- Integração com `fzf-git.sh`

## Reverter alterações

Cada script aceita o argumento `revert` para remover parte das configurações instaladas:

```bash
./setup.sh revert
./arch.sh revert
./opensuse.sh revert
