<div align="center">

<img src="assets/banner-kalman.svg" alt="Banner animado Filtro de Kalman 1D v1.0" width="100%" />

<br />

![Versão](https://img.shields.io/badge/Vers%C3%A3o-1.0-0ea5e9?style=for-the-badge)
![Linguagem](https://img.shields.io/badge/Bash%20%2B%20GNU%20Awk-MPFR%20128--bit-10b981?style=for-the-badge)
![Estabilidade](https://img.shields.io/badge/Covari%C3%A2ncia-Forma%20de%20Joseph-6366f1?style=for-the-badge)
![Autor](https://img.shields.io/badge/Autor-FelipePF-f59e0b?style=for-the-badge)

<p>
  <strong>Implementação analítica, interativa e de alta precisão do Filtro de Kalman 1D em Shell Script.</strong><br />
  Projetado para limpar ruídos de sensores, frequências, áudio e séries temporais — com menu didático para iniciantes e rigor numérico para engenharia.
</p>

<p>
  <a href="#-o-que-é-o-filtro-de-kalman">O que é</a> •
  <a href="#-para-que-serve-áudio-sensores-e-engenharia">Aplicações</a> •
  <a href="#-guia-das-variáveis-para-quem-nunca-usou">Guia das Variáveis</a> •
  <a href="#-como-funciona-por-dentro-visão-analítica">Como Funciona</a> •
  <a href="#-evolução-técnica-v08--v10">Revisão v1.0</a> •
  <a href="#-como-usar">Como Usar</a> •
  <a href="#-estudo-de-caso-real-medidastxt">Resultados Reais</a>
</p>

</div>

---

## 🎯 O que é o Filtro de Kalman?

Na vida real, **nenhum sensor é perfeito**. Seja um microfone captando som, um termômetro digital, um sensor de distância ou um medidor de frequência, toda leitura vem acompanhada de **ruído** (oscilações aleatórias que não existem no fenômeno real).

O **Filtro de Kalman** é um algoritmo recursivo criado por *Rudolf E. Kálmán* (1960) que funciona como um **estimador ótimo de estado**: a cada nova medição recebida, ele combina de forma inteligente:

1. **O que o modelo espera** (baseado no histórico anterior);
2. **O que o sensor acabou de ler** (que contém informação real + ruído).

Em vez de simplesmente fazer uma média fixa (que atrasa demais o sinal ou não sabe o quanto confiar nos dados), o Filtro de Kalman **calcula automaticamente o peso ideal** — chamado de **Ganho de Kalman ($K$)** — comparando a sua própria incerteza com o nível de ruído do sensor.

<div align="center">
  <img src="assets/kalman-signal-demo.svg" alt="Simulação animada do Filtro de Kalman 1D" width="100%" />
</div>

> **O que observar na animação acima:**
> - Os **pontos vermelhos** são leituras ruidosas de um sensor (erro RMSE de `4.40`).
> - A **linha ciano/verde** é a estimativa limpa gerada pelo Filtro de Kalman (erro cai para `1.59`, uma **redução de 63,8%** no erro real).
> - A **faixa sombreada ($\pm 2\sqrt{P}$)** representa a zona de incerteza do filtro: ela começa larga e vai se estreitando conforme o filtro acumula evidências e ganha confiança.

---

## 🌍 Para que serve? (Áudio, Sensores e Engenharia)

O Filtro de Kalman está presente em praticamente toda tecnologia moderna que precisa extrair **sinal útil** de **dados ruidosos** em tempo real:

| Área | Onde o Filtro de Kalman é aplicado | Problema prático que resolve |
| :--- | :--- | :--- |
| 🎧 **Áudio e Processamento de Sinais (DSP)** | Microfones, gravação de voz, telefonia, sintetizadores, analisadores de espectro e telecomunicações | Remove ruído de fundo estacionário, estabiliza o rastreamento de **frequência fundamental (*pitch*)**, suaviza o envelope de amplitude e evita saltos bruscos em medições de decibéis (dB). |
| 🌡️ **Sensores, Eletrônica e IoT** | Termopares, sensores ultrassônicos (HC-SR04), células de carga (balanças), GPS, acelerômetros/giroscópios (IMU) e medidores de bateria | Elimina leituras "tremidas" no display, filtra picos elétricos de interferência eletromagnética (EMI) e estima grandezas indiretas como o estado de carga (**SoC**) de baterias de lítio. |
| 🚀 **Engenharia, Controle e Robótica** | Aviação, satélites, drones, carros autônomos, braços robóticos e plantas industriais | Famoso por guiar a **missão Apollo 11 até a Lua**; funde múltiplos sensores (radar + GPS + inercial) e limpa sinais antes de controladores **PID**, evitando que ruído no termo derivativo cause vibração em motores e atuadores. |
| 📈 **Análise de Dados e Telemetria** | Séries temporais, monitoramento estrutural, métricas de rede e finanças quantitativas | Separa a tendência subjacente de flutuações aleatórias de curto prazo em tempo real (com baixíssimo custo computacional — apenas operações aritméticas simples por amostra). |

---

## 🧭 Guia das Variáveis (Para Quem Nunca Usou)

Você **não precisa dominar álgebra linear** para configurar e usar bem o `Kalman_V1.0.sh`. Pense no filtro como uma balança entre **confiar no histórico** e **confiar na leitura nova do sensor**.

### 1. As 4 variáveis que você escolhe no menu

| Variável | Nome Técnico | Explicação Simples (sem jargão) | Se você **AUMENTAR** | Se você **DIMINUIR** |
| :---: | :--- | :--- | :--- | :--- |
| **`x0`** | Estimativa inicial | Seu "chute inicial" de quanto vale o sinal antes da 1ª leitura. | Começa mais alto. | Começa mais baixo. |
| **`P0`** | Incerteza inicial | O quanto você **desconfia** do seu chute `x0`. | Filtro ignora `x0` rápido e vai logo para o sensor. | Filtro "teima" em ficar perto de `x0` nas primeiras amostras. |
| **`Q`** | Ruído de processo | O quanto o **valor real** costuma mudar de uma leitura para a próxima. | Filtro fica **mais ágil** para acompanhar mudanças rápidas (mas suaviza menos). | Filtro assume que o valor real quase não muda e **suaviza muito mais** (porém reage mais devagar). |
| **`R`** | Ruído de medição | O quanto o seu **sensor é ruidoso/impreciso** (variância $\sigma^2$ do sensor). | Filtro **desconfia do sensor** e deixa a curva bem lisa (suavização forte). | Filtro **confia no sensor** e segue quase exatamente as leituras brutas. |

> 💡 **Dica de ouro para iniciantes (`x0 = AUTO`):**
> Não sabe qual valor colocar em `x0`? No menu da v1.0, basta digitar **`auto`**!
> O filtro assume que o estado inicial é desconhecido ($P_0 \to \infty$), adota a **1ª medição como ponto de partida** ($x_1 = z_1$) e define a incerteza inicial igual ao ruído do sensor ($P_1 = R$). Isso evita que medições em torno de `60 Hz` ou `25 °C` comecem sendo puxadas artificialmente para `0`.

### 2. Veja na prática o efeito de `Q` e `R`

Na animação abaixo, o sinal real dá um salto brusco de **20 para 60** no meio da medição, com ruído no sensor. Observe como a escolha de **`Q`** e **`R`** muda completamente a resposta:

<div align="center">
  <img src="assets/kalman-tuning.svg" alt="Comparativo animado de sintonia entre Q e R" width="100%" />
</div>

### 3. Tabela de Diagnóstico Rápido ("O que mexer?")

| O que você está vendo no resultado | Causa provável | O que ajustar no menu |
| :--- | :--- | :--- |
| 📉 A estimativa ainda está **muito tremida / ruidosa** | O filtro está confiando demais no sensor | **Aumente `R`** (ex.: `0.5` ou `1.0`) ou **diminua `Q`** (ex.: `0.001`). |
| 🐢 A estimativa está **lenta demais** quando o sinal muda de verdade | Suavização excessiva | **Aumente `Q`** (ex.: `0.1` ou `0.5`) ou **diminua `R`** (ex.: `0.05`). |
| 🚀 As primeiras linhas estão **puxadas para zero** | `x0 = 0` muito distante das medições reais | Defina **`x0 = auto`** (ou coloque um `x0` próximo da média esperada e `P0` alto). |
| 🧊 A estimativa **não sai do lugar** (`K = 0`) | `P0 = 0` e `Q = 0` simultaneamente | Use `P0 > 0` (ex.: `1`) ou `Q > 0` (ex.: `0.01`). |

### 4. Entendendo as colunas que o programa mostra na saída

- **`Medição (Z)`**: o valor bruto lido do arquivo/sensor naquele instante.
- **`Estimativa (X)`**: o valor **limpo/filtrado** calculado pelo Kalman (é o resultado principal!).
- **`Ganho (K)`**: número entre `0` e `1` que mostra **quanto peso** foi dado à medição atual:
  - `K = 0.90` → 90% confiança no sensor, 10% no histórico.
  - `K = 0.10` → 10% confiança no sensor, 90% no histórico (alta suavização).
- **`Incerteza (P)`**: variância estimada do erro da estimativa atual (quanto menor, mais confiante o filtro está).
- **`Desvio (√P)`**: margem de erro na **mesma unidade** da sua medição (ex.: `± 0.17 Hz` ou `± 0.17 °C`).
- **`Resíduo (Inovação)`**: diferença $z_k - \hat{x}_{k|k-1}$ entre o que o sensor leu e o que o filtro previa — valores muito altos indicam picos de ruído ou mudanças súbitas reais.

---

## ⚙️ Como Funciona por Dentro (Visão Analítica)

O `Kalman_V1.0.sh` implementa o **Filtro de Kalman 1D Escalar** (*Random Walk / Constant State Model*):

$$x_k = x_{k-1} + w_k \quad (w_k \sim \mathcal{N}(0, Q))$$
$$z_k = x_k + v_k \quad (v_k \sim \mathcal{N}(0, R))$$

A cada amostra $k$, o algoritmo executa um **ciclo fechado de duas etapas**:

<div align="center">
  <img src="assets/kalman-cycle.svg" alt="Diagrama animado do ciclo Predição e Correção do Filtro de Kalman" width="100%" />
</div>

<details>
<summary><strong>📐 Ver detalhamento matemático completo das 5 equações da v1.0</strong></summary>

1. **Predição (*Time Update / A priori*):**
   $$\hat{x}_{k|k-1} = \hat{x}_{k-1|k-1}$$
   $$P_{k|k-1} = P_{k-1|k-1} + Q$$

2. **Inovação (Resíduo de medição):**
   $$y_k = z_k - \hat{x}_{k|k-1}$$

3. **Ganho Ótimo de Kalman:**
   $$K_k = \frac{P_{k|k-1}}{P_{k|k-1} + R}$$
   *(Com guarda explícita: se $P_{k|k-1} + R = 0$, define-se $K_k = 0$ sem erro de divisão por zero).*

4. **Atualização do Estado (*Measurement Update / A posteriori*):**
   $$\hat{x}_{k|k} = \hat{x}_{k|k-1} + K_k \cdot y_k$$

5. **Atualização da Covariância — Forma de Joseph:**
   $$P_{k|k} = (1 - K_k)^2 P_{k|k-1} + K_k^2 R$$

   **Por que a Forma de Joseph é superior?**
   Algebricamente ela equivale a $(1 - K_k)P_{k|k-1}$, porém como soma de termos quadráticos não negativos ela é **numericamente estável**: evita erro de cancelamento catastrófico e garante $P_{k|k} \ge 0$ mesmo quando $R \to 0$ ou $K_k \to 1$.

</details>

---

## 🔬 Evolução Técnica (v0.8 → v1.0)

Uma auditoria numérica e funcional foi realizada sobre a versão anterior (`v0.8`), resultando nos seguintes avanços na **`v1.0`**:

| Aspecto | Versão `v0.8` (Anterior) | Versão `v1.0` (Atual) | Impacto Técnico |
| :--- | :--- | :--- | :--- |
| **Ordem das equações** | Somava `q` ao final da iteração; na 1ª amostra `q` era omitido e `p` exibido era $P_{k+1\|k}$ | **Predição (`P + Q`) → Atualização** rigorosa em todos os passos | Exatidão matemática desde a 1ª amostra e $P_{k\|k}$ *a posteriori* real |
| **Atualização de $P$** | `p = (1 - K) * p + q` | **Forma de Joseph**: `(1 - K)² * P_pred + K² * R` | Estabilidade numérica garantida ($P \ge 0$) em regimes extremos |
| **Precisão aritmética** | `awk` padrão dependente de locale | Detecção automática de **GNU MPFR 128-bit** (`gawk -M -v PREC=128`) + `LC_NUMERIC=C` | Validado em 15 casas decimais contra Python `Decimal(prec=50)` sem desvio |
| **Estatísticas** | Não possuía resumo | **Algoritmo de Welford** (média, desvio padrão, min/max, redução %, RMS) | Evita cancelamento numérico em séries com média alta e baixa variância |
| **Inicialização** | `x = 0` fixo no código | Manual ou **`x0 = AUTO`** ($x_1 = z_1, P_1 = R$) | Elimina erro transitório inicial em sinais distantes de zero |
| **Robustez de entrada** | Linhas em branco viravam `0` silenciosamente | Ignora linhas vazias/comentários (`#`), suporta `,` e `.`, protege contra divisão por zero | Integridade dos dados mesmo em arquivos sujos ou formato pt-BR |
| **Usabilidade** | Parâmetros fixos no código-fonte | **Menu interativo completo**, presets, entrada manual, ajuda integrada, CLI e exportação CSV | Acessível para iniciantes e automatizável em pipelines Linux |

---

## 🚀 Como Usar

### Pré-requisitos
- Linux / macOS / WSL com `bash` e `awk` (se `gawk` com MPFR estiver instalado, o modo de alta precisão 128-bit é ativado automaticamente).

### 1. Modo Interativo (Recomendado)

Basta dar permissão de execução (caso ainda não tenha) e abrir o menu:

```bash
chmod +x Kalman_V1.0.sh
./Kalman_V1.0.sh
```

Você também pode abrir o menu já apontando para um arquivo específico:

```bash
./Kalman_V1.0.sh medidas.txt
```

No menu interativo você terá acesso a:
1. **Alterar todos os parâmetros em sequência** (com explicação do efeito de cada variável na tela).
2. **Alterar um parâmetro específico** (`x0`, `P0`, `Q`, `R` ou casas decimais de `1` a `15`).
3. **Aplicar presets prontos:**
   - *Padrão clássico* (`x0=0, P0=1, Q=0.01, R=0.1`)
   - *Suavização forte* (`x0=AUTO, Q=0.0001, R=1.0`)
   - *Equilibrado* (`x0=AUTO, Q=0.01, R=0.1`)
   - *Resposta rápida* (`x0=AUTO, Q=0.5, R=0.05`)
4. **Selecionar arquivo de medidas** (lista `.txt`, `.csv`, `.dat` da pasta) ou **digitar medições manualmente**.
5. **Executar o filtro** com tabela alinhada e resumo estatístico completo.
6. **Exportar resultados para CSV** (`passo,medicao_z,estimativa_x,ganho_k,incerteza_p,desvio_padrao_p,residuo`).
7. **Ajuda integrada** com resumo das fórmulas e variáveis.

### 2. Modo Linha de Comando / Automação (`--batch` e Pipes)

Ideal para scripts, testes em lote ou integração com leituras em tempo real:

```bash
# Execução direta usando arquivo e inicialização automática
./Kalman_V1.0.sh --batch -x auto -q 0.01 -r 0.1 medidas.txt

# Ajustando precisão para 10 casas decimais e exportando CSV
./Kalman_V1.0.sh --batch -x auto -q 0.005 -r 0.2 -d 10 -o saida.csv medidas.txt

# Recebendo medições diretamente via pipe (STDIN)
printf "59.8\n60.4\n59.5\n60.2\n60.1\n" | ./Kalman_V1.0.sh -x auto -q 0.001 -r 0.1

# Consultar versão e ajuda completa
./Kalman_V1.0.sh --version
./Kalman_V1.0.sh --help
```

### 3. Formato do arquivo de medições

Um valor numérico por linha. O parser aceita tanto ponto quanto vírgula decimal, além de comentários com `#` e linhas em branco:

```text
# Leituras de teste do sensor (medidas.txt)
1.0
2.0
1.5
1.8
2.2
```

---

## 📊 Estudo de Caso Real (`medidas.txt`)

Executando o `Kalman_V1.0.sh` sobre o conjunto de teste [`medidas.txt`](medidas.txt) (`1.0, 2.0, 1.5, 1.8, 2.2`) com `Q = 0.01` e `R = 0.1`:

### Cenário A — Modo Clássico (`x0 = 0`, `P0 = 1`)

| Passo `#` | Medição (`Z`) | Estimativa (`X̂`) | Ganho (`K`) | Incerteza (`P`) | Desvio (`√P`) | Resíduo (`y`) |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| 1 | `1.000000` | **`0.909910`** | `0.909910` | `0.090991` | `0.301647` | `+1.000000` |
| 2 | `2.000000` | **`1.457642`** | `0.502465` | `0.050247` | `0.224157` | `+1.090090` |
| 3 | `1.500000` | **`1.473567`** | `0.375962` | `0.037596` | `0.193897` | `+0.042358` |
| 4 | `1.800000` | **`1.578834`** | `0.322476` | `0.032248` | `0.179576` | `+0.326433` |
| 5 | `2.200000` | **`1.763320`** | `0.297000` | `0.029700` | `0.172337` | `+0.621166` |

### Cenário B — Comparativo de Desempenho (`x0 = 0` vs. `x0 = AUTO`)

| Métrica | Dados Brutos (`Z`) | Kalman (`x0 = 0, P0 = 1`) | Kalman (`x0 = AUTO`) |
| :--- | :---: | :---: | :---: |
| **Média** | `1.700000` | `1.436655` | `1.486191` |
| **Desvio Padrão Amostral** | `0.469042` | `0.318665` (**`-32.06%`**) | `0.292623` (**`-37.61%`**) |
| **Diferença RMS (`Z - X̂`)** | — | `0.329415` | `0.295424` |
| **Estimativa Final ± √P** | `2.200000` | `1.763320 ± 0.172337` | `1.784738 ± 0.172872` |

> **Análise:** No modo `x0 = AUTO`, elimina-se o viés inicial para zero na 1ª amostra (`1.000000` em vez de `0.909910`), reduzindo ainda mais a dispersão (**`-37.61%`** no desvio padrão) e aproximando a estimativa da média real das medições.

---

## 📁 Estrutura do Projeto

```text
Filtro de Kalman/
├── Kalman_V1.0.sh              # Script principal v1.0 (menu interativo + CLI + motor MPFR)
├── medidas.txt                 # Arquivo de medições de exemplo
├── README.md                   # Documentação analítica e guia didático
└── assets/
    ├── banner-kalman.svg       # Banner animado (sinal ruidoso vs. estimativa Kalman)
    ├── kalman-signal-demo.svg  # Simulação animada com banda de confiança ±2√P
    ├── kalman-tuning.svg       # Comparativo animado do efeito das variáveis Q e R
    └── kalman-cycle.svg        # Diagrama animado do ciclo Predição ↔ Correção
```

---

<div align="center">
  <sub><strong>Filtro de Kalman 1D v1.0</strong> • Criado por <strong>FelipePF</strong></sub>
</div>
