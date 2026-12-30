# Insight Touch Bar

**Os limites do Claude, do Codex e do Antigravity na Touch Bar do MacBook, e o que o agente está fazendo agora.**

![Agente trabalhando, com os limites ao lado](docs/trabalhando.png)

*English: see [README.en.md](README.en.md).*

O limite semanal costuma aparecer quando já acabou. Aqui ele fica na Touch Bar o tempo todo: verde até 79%, laranja a partir de 80%, vermelho a partir de 95%.

## O que aparece

- **Parado:** o quanto já foi da semana em cada um e quando renova.

  ![Limites da semana](docs/limites.png)

- **Agente trabalhando:** o mascote dele anima, com o que está rodando e há quanto tempo. Os limites encolhem pro canto e continuam ali.
- **Em app que tem Touch Bar própria** (Finder, navegador, Adobe): a barra é dele, e os limites ficam num botão da Control Strip.

  ![Botão da Control Strip](docs/mostrador.png)

- **Pedido de permissão do Claude Code ou do Codex:** aparece em qualquer app, com Negar e Permitir.

Nos limites vai o ícone do app instalado no seu Mac. Nenhum ícone de terceiro vem neste repositório: sem o app, aparece o mascote, como nas imagens daqui.

## Número velho não passa por atual

Cada leitura carrega a hora em que foi feita. Sem leitura nova por 15 minutos, o número fica cinza, com a idade do lado:

![Leitura de 22 horas atrás](docs/antigo.png)

Isso veio de um erro nosso. Sem resposta do Codex, o app usava o último registro local e mostrava 26% em verde. O uso real era 97%, gasto em outra máquina.

## Instalar

Precisa de um MacBook Pro com Touch Bar, macOS 13 ou mais novo e as ferramentas da Apple (`xcode-select --install`).

```bash
git clone https://github.com/Ppedro96/insight-touchbar
cd insight-touchbar
./install.sh
```

Ele compila, põe em `/Applications` e abre junto com o Mac. `./uninstall.sh` tira do login e guarda o app em zip, em `backups/`.

Pra ele ver quando o Claude Desktop termina ou pede permissão, e pra colar print e prompt, libere em Ajustes > Privacidade e Segurança > Acessibilidade. Se o app não estiver na lista, clique no + e escolha em Aplicativos. Os limites funcionam sem isso.

## De onde vem cada número

| | Fonte |
|---|---|
| **Codex** | O `codex app-server` que vem no app, a cada 5 minutos. Se ele não responder, o registro em `~/.codex`. |
| **Claude** | O arquivo que o [Insight Notch](https://github.com/Ppedro96/insight-notch) grava em `~/.pedroops/claude_usage_cache.json`. Sem ele, aparece "sem leitura". |
| **Antigravity** | Um comando seu. Só aparece se você configurar. |

O app não faz conexão própria com a internet e não lê senha nem cookie.

### Antigravity

O `agy` ainda não informa a cota fora da tela dele. Crie um executável em `~/.config/insight-touchbar/antigravity` que imprima o uso da semana, com as horas em segundos Unix. Ele roda a cada 5 minutos.

```json
{"week": 42.5, "resetsAt": 1800000000, "readAt": 1799990000}
```

## Pedido de permissão

Funciona com o gancho [`PedroAgentBridgeHook.js`](https://github.com/Ppedro96/insight-notch/blob/main/Scripts/PedroAgentBridgeHook.js) do Insight Notch. Respondeu num, some no outro.

- Os botões só valem 0,7 segundo depois de aparecer, pra um toque sem querer não aprovar nada.
- Comando que apaga, derruba ou sobrescreve (`rm -rf`, `git push --force`, `docker rm`, `DROP TABLE`, `sudo`) pede um segundo toque. A checagem é no texto inteiro, não só no pedaço que cabe na barra.
- É uma lista de padrões, não uma garantia. Comando que ela não conhece passa com um toque só.

Pra ver qual ferramenta o Claude Code está usando, `python3 hooks.py install` acrescenta um gancho no `~/.claude/settings.json`, com backup antes. `uninstall` tira.

## Ajustes

```bash
defaults write marketing.insight360.touchbar appIcons "none"         # mascotes também nos limites
defaults write marketing.insight360.touchbar show5h -bool YES        # mostra a janela de 5 horas
defaults write marketing.insight360.touchbar lang en                 # força o idioma
defaults write marketing.insight360.touchbar ownBar.com.app.x -bool NO  # usa a nossa barra nesse app
launchctl kickstart -k gui/$(id -u)/marketing.insight360.touchbar    # reinicia pra valer
```

Tocar nos limites abre nova conversa, print, prompts salvos e sessões. Os prompts ficam em `~/.config/insight-touchbar/prompts.json`.

## Limites

- Usa a API privada da Touch Bar. Uma atualização do macOS pode quebrar.
- Usamos num MacBook Pro M1 com macOS 27.4. Em Mac com Intel não foi testado.
- Depende do formato interno do Codex e dos textos dos botões do Claude Desktop, em português e inglês.

## Testar

```bash
./test.sh            # 71 casos, sem mexer na Touch Bar nem no app instalado
./test.sh --imagens  # refaz as imagens daqui, com números inventados
```

## Licença

[MIT](LICENSE). Claude, Codex e Antigravity são marcas dos donos. Este projeto não é deles nem tem ligação com eles.
