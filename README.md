# DeskcommCRM MOD — instalação local

Este repositório contém a aplicação para rodar **no próprio computador**, com Ubuntu ou Ubuntu no WSL2. O comando local inicia Supabase, aplicação, worker, scheduler, Redis e WAHA em Docker.

## Antes de começar

- Execute os comandos no terminal do **Ubuntu**, com seu usuário normal. Não use `sudo` com `pnpm` ou com `ubuntu-local.sh`.
- No **Windows com WSL2**, instale e abra o Docker Desktop. Em **Settings > Resources > WSL Integration**, habilite a distribuição Ubuntu. O comando `docker info` deve funcionar dentro do Ubuntu. O script também aceita `docker.exe` acessível pelo WSL.
- No **Ubuntu nativo**, o instalador pode instalar o Docker Engine. Se isso acontecer, saia e entre novamente na sessão Ubuntu para ativar o grupo `docker`, depois repita a instalação.
- É necessário espaço livre para as imagens Docker e para o build. O script instala Node.js 22 e pnpm 9.15.9 quando estiverem ausentes; se já houver outra versão do Node, ele pede a versão 22.

Colocar o código no disco D é opcional. No WSL2, o disco aparece em `/mnt/d`. **A pasta do projeto no D não move os dados do Docker**; configure o local dos dados do Docker Desktop separadamente se precisar liberar espaço no C.

## Instalar e abrir

No Ubuntu ou WSL2, escolha a pasta onde quer guardar o código. Exemplo para o disco D:

```bash
mkdir -p /mnt/d/Aplicativos
cd /mnt/d/Aplicativos
git clone https://github.com/betoarts/DESKCOMM-MOD.git
cd DESKCOMM-MOD
bash ubuntu-local.sh install
```

No Ubuntu nativo, use uma pasta do seu usuário, por exemplo `~/Aplicativos`, no lugar de `/mnt/d/Aplicativos`.

O instalador baixa as dependências, inicia o Supabase local, aplica `supabase/baseline.sql`, gera `.env.local`, constrói as imagens e cria o administrador. Ao terminar, imprime o endereço de acesso. O padrão é [http://localhost:3000/login](http://localhost:3000/login); se a porta estiver ocupada, use a porta mostrada pelo script.

O e-mail inicial é `admin@admin.com`. Leia a senha **no seu terminal**:

```bash
cat ~/.local/share/deskcomm-owner-password
```

Guarde essa senha. O arquivo de credenciais e o `.env.local` são locais e não entram no Git.

## Operar a instalação

Execute os comandos na raiz do projeto, dentro do Ubuntu:

| Ação | Comando |
|---|---|
| Ver estado dos serviços | `bash ubuntu-local.sh status` |
| Ver logs da aplicação | `bash ubuntu-local.sh logs app` |
| Iniciar e reconstruir as imagens | `bash ubuntu-local.sh start` |
| Atualizar o código e reconstruir | `bash ubuntu-local.sh update` |
| Parar a aplicação e o Supabase local | `bash ubuntu-local.sh stop` |
| Parar também o serviço Docker | `bash ubuntu-local.sh stop-docker` |
| Desinstalar os serviços preservando dados | `bash ubuntu-local.sh uninstall` |
| Apagar banco, volumes e credenciais locais | `bash ubuntu-local.sh uninstall --purge --yes` |

## Chamadas de voz no WhatsApp

A instalação local começa com chamadas desligadas. Para oferecer voz nesta máquina,
execute `bash ubuntu-local.sh voice-enable` na raiz do projeto. O comando inicia o
WaCalls e configura `WACALLS_API_BASE_URL=http://wacalls:8080` e um
`WACALLS_API_TOKEN` aleatório no ambiente local. A API do WaCalls não é
publicada no computador; somente a porta UDP de áudio fica disponível em
`127.0.0.1:7881`.

Depois, quem administra a organização precisa ativar **Voz** em
**Configurações > Segurança** e parear o segundo aparelho. O WhatsApp pode
bloquear a conta ao usar esse método de chamada; avalie isso antes do pareamento.

Para desligar a capacidade nesta máquina, execute `bash ubuntu-local.sh voice-disable`.
O comando para o WaCalls e preserva os dados de pareamento.

O `update` exige que o Git não tenha alterações locais. Ele usa `git pull --ff-only`, atualiza as dependências, reaplica o baseline e reconstrói as imagens.

`stop-docker` afeta **todos os projetos** que usam o Docker nessa máquina. `uninstall` preserva o banco, os volumes e as credenciais para uma reinstalação. `uninstall --purge --yes` remove esses dados locais e não pode ser desfeito.

## Se a instalação parar

- **`sudo: npm: command not found` ou `ERR_PNPM_SUDO_NOT_SUPPORTED`**: volte ao usuário normal do Ubuntu e rode `bash ubuntu-local.sh install`, sem `sudo`.
- **Docker indisponível no WSL2**: abra o Docker Desktop, habilite a integração da distribuição Ubuntu e confirme com `docker info`.
- **Docker instalado agora no Ubuntu nativo**: feche e reabra a sessão Ubuntu para ativar o grupo `docker`; então repita `bash ubuntu-local.sh install`.
- **Falta de espaço**: confira o armazenamento do Docker e do disco onde estão o projeto e os dados Docker. No Windows, mover apenas o projeto para D não move as imagens Docker.

Para acompanhar o erro do aplicativo, rode `bash ubuntu-local.sh logs app`.
