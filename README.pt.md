# Nebu — um agente pessoal de IA para macOS com seu próprio quarto em pixel-art

[English](README.md) | [Español](README.es.md) | [Français](README.fr.md) | [Italiano](README.it.md) | **Português**

Nebu é um agente pessoal local para macOS: você fala ou escreve com ele a partir de um painel flutuante (com voz local Whisper), e ele controla seu Mac com ferramentas próprias (janelas, arquivos, terminal, AppleScript, navegador), lembra preferências estáveis e vive em um quarto pixel-art («su lugarcito») onde descansa, assiste TV, joga, programa, come e dorme.

> **Estado:** projeto pessoal em lançamento público inicial (macOS Apple Silicon, beta). Foi feito para rodar **no seu próprio Mac**, com suas permissões e suas chaves. Não é um serviço em nuvem nem um chatbot web.

![Animações do Nebu no seu quarto](docs/pieza-animaciones.png)

## O que o Nebu é (e o que não é)

**O Nebu é um companheiro de desktop local e um agente pessoal de IA para macOS.** É um alien pixel-art que vive no seu próprio quartinho na sua tela e também um assistente que fala com o modelo de IA que você escolher e age no seu Mac com as permissões que você der.

- **É:** código aberto (MIT), local-first, de um único usuário, instalado pelo Terminal e movido pela sua própria API key ou por um modelo local.
- **Não é:** um serviço em nuvem, um chatbot web, uma conta para cadastro nem um bot escutando na internet. Não existe servidor do Nebu nem telemetria.

## O que ele sabe fazer

- **Painel flutuante + voz local:** pílula compacta e painel expandido; ditado com Whisper local (⌥T), mãos livres e gesto do trackpad; respostas completas em um cartão flutuante sem cortes.
- **Seu quarto:** canto em pixel-art com clima real de Rancagua (Chile, Open-Meteo), TV animada, notebook, luminária com penumbra e 15 animações próprias (descanso, comida, jogo, sono, programação, TV, música, lanche, festa, saudação, luzes…). Zoom ×2, salvar e restaurar.
- **Um agente com mãos:** tela e OCR, mouse/teclado reais com cursor próprio, AppleScript, arquivos, área de transferência, navegador headless (Playwright), busca/leitura web, relatórios, rotinas gravadas e lembretes agendados.
- **Memória e conversas:** memórias locais sem duplicatas, resumos, histórico de conversas e da área de transferência.
- **Ponte com o OpenCode:** transforma o que você dita em um prompt detalhado e envia ao OpenCode (ou fala direto com uma API).
- **Local por natureza:** todo o estado (memória, sessões, capturas) fica na sua pasta do Nebu (`~/nebu` por padrão, configurável com `NEBU_HOME`); painel e backend escutam só em `127.0.0.1`.

## A que ele pode se conectar

- **Provedores de IA (escolha um):** API do OpenCode (plano Go ou pagamento por uso), qualquer API compatível com OpenAI (OpenAI, OpenRouter, Groq, DeepSeek, Mistral, endpoint compatível do Gemini ou servidor local), ou sem chave com o modelo gratuito OpenCode headless. Offline pode recorrer ao Ollama se estiver instalado.
- **Seu Mac:** Terminal/zsh, arquivos e pastas, AppleScript, janelas e menus, mouse/teclado reais, captura de tela e OCR, área de transferência, microfone/ditado local Whisper e atalhos de Música/volume/Calendário/Lembretes.
- **Obsidian:** lê, busca, cria, adiciona e edita notas Markdown no seu cofre (um cofre Obsidian é uma pasta local de arquivos `.md`; indique o caminho ou peça para encontrá-lo). As edições pedem confirmação por padrão. A skill incluída `notas-obsidian` documenta o fluxo.
- **Navegador e web:** navegador local automatizável via `playwright-core`, busca web e leitura de páginas (as consultas vão para Bing/DuckDuckGo e as páginas são baixadas diretamente).
- **Extras opcionais:** Telegram (se configurar token/chat de bot) e `Nebu MCP`, servidor MCP local stdio que dá aos outros apps de IA os olhos e as mãos do Nebu.

## Como se usa

1. Instale e inicie pelo Terminal (veja *Instalar e executar pelo Terminal* abaixo).
2. Abra o painel (clique na pílula ou na mascote) e abra o **Centro de Controle (⚙️)** para colar sua API key e escolher idioma, modelo e plano.
3. Digite um pedido, ou segure **⌥T** (ou clique no microfone) para ditar com Whisper local.
4. Se uma ação perigosa pedir confirmação, o Nebu mostra uma pílula: **Tab/Enter/clique = aprovar**, **Esc = cancelar**. O modo somente leitura e a confirmação ficam no Centro de Controle.
5. Peça naturalmente, por exemplo: «resuma o que está na minha tela», «organize minha pasta Downloads», «faça um relatório sobre X na minha Mesa», «lembre que prefiro horário de 24 horas».

## Comandos e atalhos

### Atalhos do painel
- **⌥T** segure para falar (push-to-talk); clique no microfone para iniciar/parar o ditado.
- **⌥S** olhar minha tela (pergunta somente leitura); **⌥W** falar sobre a janela atual (somente leitura).
- **⌥N** mostrar/ocultar Nebu; **⌥P** pausar/retomar a tarefa; **Esc duas vezes** parar.
- Clique na mascote para trocar a forma de esforço; triplo clique para modo festa; arraste-a até uma borda para fixá-la. Você pode anexar arquivos/imagens soltando-os no painel.

### Comandos do chat (digite no painel)
- Fale naturalmente em inglês ou no seu idioma; ele responde no idioma definido em `language` (inglês no exemplo).
- Comandos locais divertidos sem chamar o modelo: `nebu baila`, `nebu corre`, `nebu vuela`, `nebu rey`.
- `modo turbo` (rápido, sem ferramentas) e `modo trabajar` / `modo normal` (todas as ferramentas).
- Atalhos rápidos integrados em espanhol: `¿qué hora es?`, `silencio`, `volumen 40`, `pon música`, `pausa`, `¿qué tengo en el calendario hoy?`, `mis recordatorios`, `resume el portapapeles`, `abre el portapapeles`. Pedidos livres funcionam em qualquer idioma suportado pelo agente.

### Comandos de Terminal (da pasta clonada, geralmente `~/nebu`)
- `./scripts/instalar.sh` — verifica requisitos, instala a dependência, compila helper + app e inicia o painel. Adicione `--login` para criar o atalho em `/Applications` e iniciar ao fazer login.
- `./scripts/start-panel.sh` / `./scripts/stop-panel.sh` — iniciar ou parar o painel.
- `./scripts/self-test.sh` — autoteste do backend (desenvolvimento; usar com `NEBU_DEBUG=1`).
- `./scripts/nebu-backup.sh backup` — backup local cifrado; também `verify` e `restore`.

## Idiomas

- **Respostas do agente:** **inglês por padrão**; também responde em espanhol, francês, italiano, português, alemão ou **espanhol do Chile (`es-CL`, opcional)** conforme `language` em `config.json` (e se adapta ao idioma em que você escreve). A transcrição do Whisper segue o mesmo ajuste.
- **Este README:** English (padrão), Español, Français, Italiano, Português.
- **Interface do painel:** por enquanto em espanhol; a localização completa está no roteiro.

## O Nebu rouba meus dados? (privacidade em palavras simples)

**Sem telemetria, sem analytics, sem servidor do mantenedor.** O Nebu não envia suas informações ao autor do projeto e não tem código de rastreamento. Tudo o que ele salva fica no seu Mac, a menos que você ou o modelo configurado peçam para ir à internet.

- **Onde ficam seus dados:** memória, conversas, capturas, anexos, histórico da área de transferência, logs e backups cifrados ficam na sua pasta Nebu (`~/nebu` por padrão, ou `NEBU_HOME`) com permissões apenas do proprietário (600/700). Sua API key fica no Chaveiro do macOS, não em `config.json`.
- **Exposição de rede:** painel (`127.0.0.1:47820`) e backend (`127.0.0.1:47821`) escutam só em loopback, não são acessíveis pela internet/LAN e rejeitam requisições de origem de navegador (proteção CSRF/DNS-rebinding). Endpoints de teste/debug só existem com `NEBU_DEBUG=1`.
- **O que sai do seu Mac, e só quando necessário:**
  - O texto digitado/ditado e capturas/arquivos/área de transferência que você pede ao Nebu para analisar são enviados ao **provedor de IA que você configurar** (OpenCode por padrão, ou seu endpoint compatível com OpenAI; com Ollama local ficam locais). A política de privacidade desse provedor se aplica.
  - Buscas web vão para Bing/DuckDuckGo e as páginas que você pede para abrir são baixadas diretamente.
  - Se ativar Telegram, essas mensagens passam pela API do Telegram.
  - O widget de clima do quarto consulta o Open-Meteo para Rancagua.
- **Controles de segurança:** confirmação antes de ações perigosas por padrão (`confirm_dangerous: true`: `shell`, `write_file`, `move_file`, `trash`, `opencode_send`, `applescript`, rotinas), modo somente leitura, defesas contra injeção de prompt que bloqueiam ferramentas perigosas até você confirmar, API keys/tokens excluídos do histórico da área de transferência e backups cifrados (**guarde `~/.nebu-backup.key` fora do Mac**; sem ela os backups não podem ser restaurados).
- **Limites honestos:** o Nebu é poderoso por design — pode executar comandos e controlar seu Mac com suas permissões de usuário. Trate-o como código que você escolhe executar: mantenha backups, use modo somente leitura na dúvida e não instale skills de terceiros não confiáveis. Nenhum software é 100% seguro. Veja [`SECURITY.md`](SECURITY.md) para o modelo de ameaças.

## Requisitos

- macOS 14+ em Apple Silicon (testado no macOS 27, M1, 1280×800).
- Node.js ≥ 20 (única dependência: `playwright-core`, fixada no `package-lock.json`).
- Command line tools do Xcode (`swiftc`) para compilar o painel e o helper nativo.
- Permissões do macOS sob demanda: Acessibilidade, Gravação de Tela, Microfone, Monitoramento de Entrada, Automação.
- Um provedor de IA: chave API do OpenCode (plano Go ou pagamento por uso), **ou qualquer API compatível com OpenAI**, **ou** OpenCode headless sem chave, **ou** Ollama local offline.

## Chave de API: quais provedores funcionam?

1. **API do OpenCode (padrão):** crie uma chave em OpenCode Console → API keys e cole no Centro de Controle (⚙️) do painel. Ela fica no Chaveiro do macOS. Escolha plano «Go» ou «Pago por uso».
2. **Qualquer provedor compatível com OpenAI:** defina `api_base` e `model` em `config.json` (ou `POST /config`) e salve a chave pelo Centro de Controle. Exemplos: OpenAI (`https://api.openai.com/v1`), OpenRouter, Groq, DeepSeek, Mistral, endpoint compatível do Gemini ou servidor local. A API nativa da Anthropic não é compatível com OpenAI; use um gateway/proxy ou o OpenCode.
3. **Sem chave:** o Nebu usa o modelo gratuito do OpenCode headless (`opencode/muse-ember-1.1-free`) pela CLI local `opencode`; offline recorre ao Ollama se instalado.

```json
{ "language": "pt", "api_base": "https://api.openai.com/v1", "model": "gpt-4.1-mini", "plan": "payg", "confirm_dangerous": true }
```

## Instalar e executar pelo Terminal (recomendado)

Não precisa de DMG nem de conta Apple Developer: o Nebu roda localmente na pasta clonada.

```bash
git clone https://github.com/cholitobenja/nebu.git ~/nebu
cd ~/nebu
./scripts/instalar.sh
```

`instalar.sh` verifica Node 20+ e Swift, roda `npm ci` se necessário, cria `config.json` (600) a partir de `config.example.json`, compila o helper e o `Nebu.app`, e inicia o painel. Use `./scripts/instalar.sh --login` para também criar o atalho em `/Applications` e iniciar o Nebu ao fazer login.

- Configure sua chave de API (e modelo/plano) no **Centro de Controle (⚙️)** do painel; a chave fica no Chaveiro do macOS.
- `config.example.json` ativa `"confirm_dangerous": true` e define `"language": "en"`.
- Para rodar os testes em desenvolvimento: `NEBU_DEBUG=1 ./scripts/start-panel.sh` (o backend herda o modo debug; caso contrário, os endpoints de teste respondem 404).

Passos manuais (equivalentes): `npm ci && cp config.example.json config.json && chmod 600 config.json && ./scripts/build-helper.sh && ./scripts/build-panel.sh && ./scripts/start-panel.sh`.

## Estrutura

```
panel/  app macOS (Swift/AppKit): painel, voz, quarto pixel-art, HTTP local
agent/  backend Node (server.mjs): loop do agente, ferramentas, memória, segurança
helper/ helper nativo (AX, teclado, janelas, capturas)
mcp/    servidor MCP stdio (Nebu MCP)
nebu/   assets e animações pixel-art
scripts/ build, instalação, testes, backups e exportação pública
```

## Testes

Inicie o Nebu com `NEBU_DEBUG=1 ./scripts/start-panel.sh` antes de rodá-los.

```bash
./scripts/self-test.sh
./scripts/ui-test.sh
python3 scripts/lugarcito-test.py
python3 scripts/seguridad-test.py
./scripts/smoke.sh
```

## Limitações conhecidas

- Apenas macOS Apple Silicon.
- Um único usuário local, sem login, contas ou sincronização. Qualquer processo do seu usuário pode ler seus arquivos (por isso as permissões são 600/700).
- O agente tem ferramentas poderosas (`shell`, `write_file`, `opencode_send`, cliques reais). Trate-o como código rodando com suas permissões: modo somente leitura, confirmações e filtros reduzem o risco, mas nenhuma IA é 100 % imune.
- A interface do painel ainda está em espanhol; respostas do agente e documentação são multilíngues (inglês padrão).
- Backups locais cifrados; guarde `~/.nebu-backup.key` em local seguro (gerenciador de senhas ou outro dispositivo).
- **Licença:** MIT (veja [`LICENSE`](LICENSE)); todos os assets visuais são originais (veja [`ASSETS.md`](ASSETS.md)). Dependências de software de terceiros mantêm suas licenças.

## Relatar problemas de segurança

Leia [`SECURITY.md`](SECURITY.md). Não abra issue pública com detalhes de exploração; use o canal privado do GitHub ou fale com o mantenedor em privado.
