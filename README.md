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

### SSH no Termux pela Tailscale

Para configurar ou reparar apenas o servidor SSH do Termux, use
`termux-ssh.sh`. Ele instala OpenSSH e `termux-services`, configura a porta 8022,
solicita uma senha quando necessário, ativa o serviço persistente e instala um
hook para o app Termux:Boot. Um endereço Tailscale pode ser passado ao script
para que ele imprima os comandos exatos de conexão:

```bash
curl --retry 3 -fsSL https://raw.githubusercontent.com/SaganGromov/nice_terminal/master/termux-ssh.sh | bash -s -- 100.109.228.120
```

Do WSL, a conexão correspondente usa explicitamente a porta não privilegiada do
Termux: `ssh -p 8022 u0_a363@100.109.228.120`. Para iniciar o serviço logo após
reiniciar o Android, instale o Termux:Boot pela mesma fonte do Termux e abra o
app uma vez.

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
compilação, Python, Node.js, OpenSSH, `gh`, Neovim, Rclone, editores e utilitários
comuns; configura o shell padrão pelo mecanismo nativo do Termux; adiciona uma
Nerd Font, esquema de cores, teclas extras, scrollback, integração do Git com
`delta` e acesso ao armazenamento compartilhado do Android.

O mesmo script instala versões atuais do Codex CLI e Claude Code adaptadas para
Android/Termux e abre os fluxos interativos de login do GitHub, ChatGPT/Codex e
Claude. Ele também configura o Git com a conta autenticada e importa uma versão
portável do fluxo de trabalho usado pelo autor: `clonrepo`, seletor de
repositórios com Ctrl+T, `vai`, criação e administração de repositórios,
pesquisa com FZF, PDF, arquivos compactados, YouTube e helpers do Google Drive.

Reserve pelo menos 2 GB livres e mantenha o aparelho conectado durante a
instalação. Codex e Claude ainda não distribuem binários oficiais para Android:
o script usa o build Android do
[`wallentx/codex-termux`](https://github.com/wallentx/codex-termux) e um
instalador fixado e verificado do
[`claude-code-android`](https://github.com/ferrumclaudepilgrim/claude-code-android),
que baixa o binário oficial da Anthropic, confere o checksum publicado e adapta
o carregador para o Termux. Esses componentes são workarounds comunitários e
não suporte oficial dos fornecedores.

Se o canal de pacotes do Termux no aparelho não oferecer `glibc-repo` (como
ocorre em algumas variantes do app), o script usa automaticamente Claude Code
`2.1.112`, a última versão JavaScript que executa diretamente no Android, e
desativa a atualização nativa incompatível. Codex continua sendo instalado pelo
build Android atual.

Para os helpers de Google Drive, o instalador abre `rclone config`; crie um
remote chamado exatamente `meuDrive`. O clipboard requer também o app
Termux:API instalado pela mesma fonte usada para o app Termux.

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
