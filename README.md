# nice_terminal

Scripts para configurar um terminal mais produtivo e visualmente agradável em Linux, com Zsh, Oh My Zsh, FZF, fd, bat, git-delta, eza, tlrc, thefuck, zoxide, plugins de Zsh e integração com `fzf-git.sh`.

## Sistemas suportados

- Arch Linux: `arch.sh`
- openSUSE: `opensuse.sh`
- Distribuições baseadas em `apt` com Homebrew Linux: `setup.sh`
- Termux em Android (instalação nova): `termux.sh`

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

Para uma instalação completamente nova do Termux, instale o app pelo
[F-Droid](https://f-droid.org/packages/com.termux/) ou pelos
[releases oficiais no GitHub](https://github.com/termux/termux-app/releases),
abra o Termux e execute:

```bash
pkg update -y && pkg install -y curl && curl -fsSL https://raw.githubusercontent.com/SaganGromov/nice_terminal/master/termux.sh | bash
```

Aceite a solicitação de acesso ao armazenamento do Android quando ela aparecer.
O script pode ser executado novamente com segurança se uma conexão cair ou uma
etapa for interrompida.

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

No Termux, o script também atualiza a instalação base, instala ferramentas de
compilação, Python, Node.js, OpenSSH, editores e utilitários comuns; configura o
shell padrão pelo mecanismo nativo do Termux; adiciona uma Nerd Font, esquema de
cores, teclas extras, scrollback, integração do Git com `delta` e acesso ao
armazenamento compartilhado do Android.

Como o `thefuck` não é compatível com o Python atual do Termux, essa versão usa
a correção nativa do Zsh (`setopt correct`) no lugar dele.

## Reverter alterações

Cada script aceita o argumento `revert` para remover parte das configurações instaladas:

```bash
./setup.sh revert
./arch.sh revert
./opensuse.sh revert
./termux.sh revert
```

O `revert` do Termux remove apenas as configurações gerenciadas pelo script e
mantém os pacotes e repositórios baixados para evitar apagar ferramentas ou
alterações do usuário.
