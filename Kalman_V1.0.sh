#!/usr/bin/env bash
#
# Kalman_V1.0.sh – Filtro de Kalman 1D Interativo em Shell (awk / gawk MPFR)
# Versão: 1.0 | Criado por FelipePF
#
# Modelo matemático (Filtro de Kalman 1D escalar – estado constante com ruído de processo):
#   Estado:  x_k = x_{k-1} + w_k,   w_k ~ N(0, Q)
#   Medição: z_k = x_k     + v_k,   v_k ~ N(0, R)
#
# Etapas em cada amostra k:
#   1) Predição (a priori):
#        x_pred = x_{k-1|k-1}
#        P_pred = P_{k-1|k-1} + Q
#   2) Inovação (resíduo):
#        y_k    = z_k - x_pred
#   3) Ganho de Kalman:
#        K_k    = P_pred / (P_pred + R)
#   4) Atualização do estado (a posteriori):
#        x_{k|k} = x_pred + K_k * y_k
#   5) Atualização da incerteza (Forma de Joseph – numericamente estável, garante P >= 0):
#        P_{k|k} = (1 - K_k)^2 * P_pred + K_k^2 * R
#
# Uso interativo:
#   ./Kalman_V1.0.sh [arquivo_de_medidas]
#
# Uso direto (não interativo / batch):
#   ./Kalman_V1.0.sh --batch [opções] <arquivo_de_medidas>
#   cat medidas.txt | ./Kalman_V1.0.sh [opções]

set -u

# ==============================================================================
# Configurações padrão
# ==============================================================================
VERSION="1.0"
DEFAULT_AUTO_X0=0
DEFAULT_X0="0"
DEFAULT_P0="1"
DEFAULT_Q="0.01"
DEFAULT_R="0.1"
DEFAULT_DECIMALS=6

AUTO_X0="$DEFAULT_AUTO_X0"
X0="$DEFAULT_X0"
P0="$DEFAULT_P0"
Q="$DEFAULT_Q"
R="$DEFAULT_R"
DECIMALS="$DEFAULT_DECIMALS"
INPUT_FILE=""
OUTPUT_CSV=""
BATCH_MODE=0
TMP_MANUAL=""

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

# Detecção de precisão interna (GNU MPFR via gawk -M se disponível)
AWK_CMD=(awk)
PREC_LABEL="Ponto flutuante IEEE-754 (64-bit)"
if command -v gawk >/dev/null 2>&1 && LC_NUMERIC=C gawk -M -v PREC=128 'BEGIN { exit 0 }' >/dev/null 2>&1; then
  AWK_CMD=(gawk -M -v PREC=128)
  PREC_LABEL="Alta precisão (GNU MPFR 128-bit)"
fi

# Cores ANSI (apenas quando a saída é um terminal)
if [[ -t 1 ]]; then
  C_RESET=$'\033[0m'
  C_BOLD=$'\033[1m'
  C_DIM=$'\033[2m'
  C_CYAN=$'\033[36m'
  C_GREEN=$'\033[32m'
  C_YELLOW=$'\033[33m'
  C_RED=$'\033[31m'
  C_BLUE=$'\033[34m'
else
  C_RESET=""
  C_BOLD=""
  C_DIM=""
  C_CYAN=""
  C_GREEN=""
  C_YELLOW=""
  C_RED=""
  C_BLUE=""
fi

cleanup() {
  if [[ -n "$TMP_MANUAL" && -f "$TMP_MANUAL" ]]; then
    rm -f -- "$TMP_MANUAL"
  fi
}
trap cleanup EXIT

# ==============================================================================
# Funções utilitárias e validação
# ==============================================================================
print_usage() {
  cat <<EOF
Uso: $(basename "$0") [OPÇÕES] [ARQUIVO]

Sem opções (em terminal), abre o menu interativo.
Se receber dados via pipe (STDIN) ou com --batch, executa diretamente.

Opções:
  -b, --batch           Executa sem abrir o menu interativo
  -x, --x0 VALOR        Estimativa inicial x0 (número ou "auto" para usar 1ª medição)
  -p, --p0 VALOR        Incerteza inicial P0 (>= 0)
  -q, --q VALOR         Ruído de processo Q (>= 0)
  -r, --r VALOR         Ruído de medição R (>= 0)
  -d, --decimals N      Casas decimais na exibição (1 a 15; padrão: $DEFAULT_DECIMALS)
  -o, --csv ARQUIVO     Exporta os resultados para um arquivo CSV
  -v, --version         Mostra a versão do filtro
  -h, --help            Mostra esta ajuda
EOF
}

normalize_number() {
  local raw="$1"
  # Remove espaços externos e troca vírgula decimal por ponto
  raw="${raw#"${raw%%[![:space:]]*}"}"
  raw="${raw%"${raw##*[![:space:]]}"}"
  raw="${raw//,/.}"
  printf '%s' "$raw"
}

is_number() {
  local val="$1"
  [[ "$val" =~ ^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?$ ]]
}

is_non_negative() {
  local val="$1"
  is_number "$val" || return 1
  LC_NUMERIC=C awk -v v="$val" 'BEGIN { exit !((v + 0) >= 0) }'
}

is_valid_decimals() {
  local val="$1"
  [[ "$val" =~ ^[0-9]+$ ]] && (( val >= 1 && val <= 15 ))
}

clear_screen() {
  if [[ -t 1 && -n "${TERM:-}" && "${TERM:-}" != "dumb" ]]; then
    clear
  fi
}

pause_prompt() {
  printf '\n%sPressione Enter para continuar...%s' "$C_DIM" "$C_RESET"
  read -r _ || true
}

count_valid_measurements() {
  local file="$1"
  [[ -n "$file" && -f "$file" && -r "$file" ]] || { echo "0"; return; }
  LC_NUMERIC=C awk '
    {
      line = $0
      sub(/\r$/, "", line)
      sub(/^[ \t]+/, "", line)
      sub(/[ \t]+$/, "", line)
      if (line == "" || line ~ /^#/) next
      if (line ~ /^[+-]?[0-9]+,[0-9]+$/) {
        sub(/,/, ".", line)
        tok = line
      } else {
        split(line, parts, /[ \t;]+/)
        tok = parts[1]
        if (tok ~ /^[+-]?[0-9]+,[0-9]+$/) sub(/,/, ".", tok)
      }
      if (tok ~ /^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?$/) {
        valid++
      }
    }
    END { print valid + 0 }
  ' "$file"
}

# ==============================================================================
# Motor matemático do Filtro de Kalman 1D
# ==============================================================================
run_kalman() {
  local source_file="$1"
  local csv_out="${2:-}"
  local show_table="${3:-1}"

  if [[ "$source_file" != "-" && ! -r "$source_file" ]]; then
    printf '%sErro:%s arquivo não encontrado ou sem permissão de leitura: %s\n' \
      "$C_RED" "$C_RESET" "$source_file" >&2
    return 1
  fi

  LC_NUMERIC=C "${AWK_CMD[@]}" \
    -v auto_x0="$AUTO_X0" \
    -v x0="$X0" \
    -v p0="$P0" \
    -v q_in="$Q" \
    -v r_in="$R" \
    -v dec="$DECIMALS" \
    -v csv_out="$csv_out" \
    -v show_table="$show_table" \
    -v c_bold="$C_BOLD" \
    -v c_cyan="$C_CYAN" \
    -v c_green="$C_GREEN" \
    -v c_yellow="$C_YELLOW" \
    -v c_dim="$C_DIM" \
    -v c_reset="$C_RESET" \
    '
    BEGIN {
      x = x0 + 0
      p = p0 + 0
      q = q_in + 0
      r = r_in + 0
      if (p < 0) p = 0
      if (q < 0) q = 0
      if (r < 0) r = 0

      n = 0
      skipped = 0
      mean_z = 0; m2_z = 0
      mean_x = 0; m2_x = 0
      sum_sq_diff = 0
      min_z = 0; max_z = 0
      min_x = 0; max_x = 0

      col_w = dec + 8
      if (col_w < 13) col_w = 13

      fmt_num = sprintf("%%%d.%df", col_w, dec)
      fmt_k   = sprintf("%%%d.%df", (dec + 4 > 10 ? dec + 4 : 10), dec)
      fmt_csv = sprintf("%%d,%%.%df,%%.%df,%%.%df,%%.%df,%%.%df,%%.%df\n", dec, dec, dec, dec, dec, dec)

      if (csv_out != "") {
        print "passo,medicao_z,estimativa_x,ganho_k,incerteza_p,desvio_padrao_p,residuo" > csv_out
      }

      if (show_table == 1) {
        printf("\n%s%s", c_bold, c_cyan)
        printf("%5s | %*s | %*s | %*s | %*s | %*s | %*s\n", \
          "#", col_w, "Medição (Z)", col_w, "Estimativa (X)", \
          (dec + 4 > 10 ? dec + 4 : 10), "Ganho (K)", \
          col_w, "Incerteza (P)", col_w, "Desvio (√P)", col_w, "Resíduo")
        printf("%s", c_reset)
        sep_len = 5 + 3 + col_w + 3 + col_w + 3 + (dec + 4 > 10 ? dec + 4 : 10) + 3 + col_w + 3 + col_w + 3 + col_w
        for (i = 0; i < sep_len; i++) printf("-")
        printf("\n")
      }
    }

    {
      # Limpeza da linha (suporta CRLF, comentários # e vírgula decimal)
      line = $0
      sub(/\r$/, "", line)
      sub(/^[ \t]+/, "", line)
      sub(/[ \t]+$/, "", line)
      if (line == "" || line ~ /^#/) next

      if (line ~ /^[+-]?[0-9]+,[0-9]+$/) {
        sub(/,/, ".", line)
        tok = line
      } else {
        split(line, parts, /[ \t;]+/)
        tok = parts[1]
        if (tok ~ /^[+-]?[0-9]+,[0-9]+$/) sub(/,/, ".", tok)
      }

      if (tok !~ /^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]+)?$/) {
        skipped++
        next
      }

      z = tok + 0
      n++

      if (n == 1 && auto_x0 == 1) {
        # Estado inicial desconhecido (P0 -> infinito):
        # K_1 = 1, x_{1|1} = z_1, P_{1|1} = R
        K = 1
        x = z
        p = r
        innov = 0
      } else {
        # 1) Etapa de Predição (a priori)
        x_pred = x
        p_pred = p + q

        # 2) Inovação (resíduo entre medição e predição)
        innov = z - x_pred

        # 3) Ganho de Kalman (com proteção contra divisão por zero)
        denom = p_pred + r
        if (denom == 0) {
          K = 0
        } else {
          K = p_pred / denom
        }

        # 4) Atualização da estimativa (a posteriori)
        x = x_pred + K * innov

        # 5) Atualização da incerteza – Forma de Joseph:
        #    P_{k|k} = (1 - K)^2 * P_pred + K^2 * R
        one_minus_K = 1 - K
        p = (one_minus_K * one_minus_K) * p_pred + (K * K) * r
        if (p < 0) p = 0
      }

      std_p = sqrt(p)

      # Estatísticas online com algoritmo de Welford (evita cancelamento numérico)
      if (n == 1) {
        min_z = z; max_z = z
        min_x = x; max_x = x
      } else {
        if (z < min_z) min_z = z
        if (z > max_z) max_z = z
        if (x < min_x) min_x = x
        if (x > max_x) max_x = x
      }

      dz = z - mean_z
      mean_z += dz / n
      m2_z += dz * (z - mean_z)

      dx = x - mean_x
      mean_x += dx / n
      m2_x += dx * (x - mean_x)

      diff_zx = z - x
      sum_sq_diff += diff_zx * diff_zx

      if (show_table == 1) {
        printf("%5d | " fmt_num " | %s" fmt_num "%s | " fmt_k " | " fmt_num " | " fmt_num " | " fmt_num "\n", \
          n, z, c_green, x, c_reset, K, p, std_p, innov)
      }

      if (csv_out != "") {
        printf(fmt_csv, n, z, x, K, p, std_p, innov) >> csv_out
      }
    }

    END {
      if (csv_out != "") {
        close(csv_out)
      }

      if (n == 0) {
        printf("\n%sNenhuma medição numérica válida foi encontrada na entrada.%s\n", c_yellow, c_reset)
        exit 2
      }

      std_z = (n > 1) ? sqrt(m2_z / (n - 1)) : 0
      std_x = (n > 1) ? sqrt(m2_x / (n - 1)) : 0
      rms_diff = sqrt(sum_sq_diff / n)

      printf("\n%s%s=== RESUMO ESTATÍSTICO ===%s\n", c_bold, c_cyan, c_reset)
      printf("  Amostras processadas    : %d", n)
      if (skipped > 0) {
        printf("  %s(%d linha(s) não numérica(s) ignorada(s))%s", c_yellow, skipped, c_reset)
      }
      printf("\n")
      printf("  Última estimativa (x)   : %s%.*f%s  (± %.*f, P = %.*f, K = %.*f)\n", \
        c_green, dec, x, c_reset, dec, sqrt(p), dec, p, dec, K)
      printf("  Média (Bruto -> Filtro) : %.*f  ->  %.*f\n", dec, mean_z, dec, mean_x)
      printf("  Faixa Bruta [min..max]  : [%.*f .. %.*f]\n", dec, min_z, dec, max_z)
      printf("  Faixa Filtrada          : [%.*f .. %.*f]\n", dec, min_x, dec, max_x)

      if (n > 1) {
        printf("  Desvio padrão amostral  : %.*f  ->  %.*f", dec, std_z, dec, std_x)
        if (std_z > 0) {
          red = (1 - (std_x / std_z)) * 100
          printf("  (variação: %+.2f%%)", -red)
        }
        printf("\n")
      }
      printf("  Diferença RMS (Z - X)   : %.*f\n", dec, rms_diff)

      if (csv_out != "") {
        printf("\n%sResultados exportados com sucesso para:%s %s\n", c_green, c_reset, csv_out)
      }
    }
    ' "$source_file"
}

# ==============================================================================
# Funções do Menu Interativo
# ==============================================================================
prompt_x0() {
  printf '\n%s[x0] Estimativa inicial do estado%s\n' "$C_BOLD$C_CYAN" "$C_RESET"
  printf '  Para que serve: valor inicial esperado do sinal antes da 1ª medição.\n'
  printf '  Efeito prático: se o sinal fica longe de 0 (ex.: 60 Hz, 25 °C), usar\n'
  printf '                  "auto" inicializa x com a 1ª medição (z1) e evita\n'
  printf '                  o erro transitório inicial puxando para zero.\n'
  if [[ "$AUTO_X0" -eq 1 ]]; then
    printf '  Valor atual   : %sAUTO (usa 1ª medição)%s\n' "$C_GREEN" "$C_RESET"
  else
    printf '  Valor atual   : %s%s%s\n' "$C_GREEN" "$X0" "$C_RESET"
  fi
  while true; do
    printf '  Novo valor (número, "auto", ou Enter para manter): '
    local input
    IFS= read -r input || return 0
    [[ -z "$input" ]] && return 0
    local lower="${input,,}"
    if [[ "$lower" == "auto" || "$lower" == "a" ]]; then
      AUTO_X0=1
      printf '  %s-> x0 definido para AUTO (1ª medição).%s\n' "$C_GREEN" "$C_RESET"
      return 0
    fi
    local norm
    norm="$(normalize_number "$input")"
    if is_number "$norm"; then
      AUTO_X0=0
      X0="$norm"
      printf '  %s-> x0 definido para %s.%s\n' "$C_GREEN" "$X0" "$C_RESET"
      return 0
    fi
    printf '  %sValor inválido. Digite um número (ex.: 0, 1.5, -2.3) ou "auto".%s\n' "$C_RED" "$C_RESET"
  done
}

prompt_p0() {
  printf '\n%s[P0] Incerteza inicial da estimativa (variância inicial)%s\n' "$C_BOLD$C_CYAN" "$C_RESET"
  printf '  Para que serve: mede o quanto você desconfia da estimativa inicial x0.\n'
  printf '  Efeito prático: P0 ALTO  -> confia pouco em x0, converge rápido às medições.\n'
  printf '                  P0 BAIXO -> confia muito em x0, demora mais para sair dele.\n'
  if [[ "$AUTO_X0" -eq 1 ]]; then
    printf '  %sNota: no modo x0=AUTO, a incerteza após z1 é automaticamente P1 = R.%s\n' "$C_YELLOW" "$C_RESET"
  fi
  printf '  Valor atual   : %s%s%s\n' "$C_GREEN" "$P0" "$C_RESET"
  while true; do
    printf '  Novo valor (>= 0, ou Enter para manter): '
    local input
    IFS= read -r input || return 0
    [[ -z "$input" ]] && return 0
    local norm
    norm="$(normalize_number "$input")"
    if is_non_negative "$norm"; then
      P0="$norm"
      printf '  %s-> P0 definido para %s.%s\n' "$C_GREEN" "$P0" "$C_RESET"
      return 0
    fi
    printf '  %sValor inválido. P0 deve ser um número >= 0 (ex.: 1, 10, 0.5).%s\n' "$C_RED" "$C_RESET"
  done
}

prompt_q() {
  printf '\n%s[Q] Ruído de processo (variância da variação real do sinal)%s\n' "$C_BOLD$C_CYAN" "$C_RESET"
  printf '  Para que serve: indica quanto o valor REAL pode mudar entre uma amostra e outra.\n'
  printf '  Efeito prático: Q BAIXO (ex.: 0.0001) -> assume sinal quase constante (suaviza mais).\n'
  printf '                  Q ALTO  (ex.: 0.5)    -> acompanha mudanças rápidas do sinal.\n'
  printf '  Valor atual   : %s%s%s\n' "$C_GREEN" "$Q" "$C_RESET"
  while true; do
    printf '  Novo valor (>= 0, ou Enter para manter): '
    local input
    IFS= read -r input || return 0
    [[ -z "$input" ]] && return 0
    local norm
    norm="$(normalize_number "$input")"
    if is_non_negative "$norm"; then
      Q="$norm"
      printf '  %s-> Q definido para %s.%s\n' "$C_GREEN" "$Q" "$C_RESET"
      return 0
    fi
    printf '  %sValor inválido. Q deve ser um número >= 0 (ex.: 0.01, 1e-4).%s\n' "$C_RED" "$C_RESET"
  done
}

prompt_r() {
  printf '\n%s[R] Ruído de medição (variância do ruído do sensor)%s\n' "$C_BOLD$C_CYAN" "$C_RESET"
  printf '  Para que serve: representa o nível de ruído/erro das leituras do sensor (σ²).\n'
  printf '  Efeito prático: R ALTO  (ex.: 1.0)  -> confia menos no sensor, suaviza forte.\n'
  printf '                  R BAIXO (ex.: 0.01) -> confia muito no sensor, segue as leituras.\n'
  printf '  Valor atual   : %s%s%s\n' "$C_GREEN" "$R" "$C_RESET"
  while true; do
    printf '  Novo valor (>= 0, ou Enter para manter): '
    local input
    IFS= read -r input || return 0
    [[ -z "$input" ]] && return 0
    local norm
    norm="$(normalize_number "$input")"
    if is_non_negative "$norm"; then
      R="$norm"
      printf '  %s-> R definido para %s.%s\n' "$C_GREEN" "$R" "$C_RESET"
      return 0
    fi
    printf '  %sValor inválido. R deve ser um número >= 0 (ex.: 0.1, 0.5).%s\n' "$C_RED" "$C_RESET"
  done
}

prompt_decimals() {
  printf '\n%s[Casas decimais] Precisão exibida na tabela e no CSV%s\n' "$C_BOLD$C_CYAN" "$C_RESET"
  printf '  Para que serve: define quantas casas decimais mostrar (os cálculos internos\n'
  printf '                  sempre mantêm a precisão máxima disponível).\n'
  printf '  Valor atual   : %s%s%s\n' "$C_GREEN" "$DECIMALS" "$C_RESET"
  while true; do
    printf '  Novo valor (inteiro de 1 a 15, ou Enter para manter): '
    local input
    IFS= read -r input || return 0
    [[ -z "$input" ]] && return 0
    if is_valid_decimals "$input"; then
      DECIMALS="$input"
      printf '  %s-> Casas decimais definidas para %s.%s\n' "$C_GREEN" "$DECIMALS" "$C_RESET"
      return 0
    fi
    printf '  %sValor inválido. Digite um número inteiro entre 1 e 15.%s\n' "$C_RED" "$C_RESET"
  done
}

menu_edit_all() {
  clear_screen
  printf '%s%s=== CONFIGURAR TODOS OS PARÂMETROS ===%s\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
  printf 'Pressione Enter em qualquer item para manter o valor atual.\n'
  prompt_x0
  prompt_p0
  prompt_q
  prompt_r
  prompt_decimals
  pause_prompt
}

menu_edit_single() {
  while true; do
    clear_screen
    printf '%s%s=== ALTERAR PARÂMETRO ESPECÍFICO ===%s\n\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
    if [[ "$AUTO_X0" -eq 1 ]]; then
      printf '  1) x0 – Estimativa inicial   [atual: %sAUTO%s]\n' "$C_GREEN" "$C_RESET"
    else
      printf '  1) x0 – Estimativa inicial   [atual: %s%s%s]\n' "$C_GREEN" "$X0" "$C_RESET"
    fi
    printf '  2) P0 – Incerteza inicial    [atual: %s%s%s]\n' "$C_GREEN" "$P0" "$C_RESET"
    printf '  3) Q  – Ruído de processo    [atual: %s%s%s]\n' "$C_GREEN" "$Q" "$C_RESET"
    printf '  4) R  – Ruído de medição     [atual: %s%s%s]\n' "$C_GREEN" "$R" "$C_RESET"
    printf '  5) Casas decimais na saída   [atual: %s%s%s]\n' "$C_GREEN" "$DECIMALS" "$C_RESET"
    printf '  0) Voltar ao menu principal\n\n'
    printf 'Escolha uma opção: '
    local opt
    IFS= read -r opt || return 0
    case "$opt" in
      1) prompt_x0; pause_prompt ;;
      2) prompt_p0; pause_prompt ;;
      3) prompt_q; pause_prompt ;;
      4) prompt_r; pause_prompt ;;
      5) prompt_decimals; pause_prompt ;;
      0|"") return 0 ;;
      *) printf '%sOpção inválida.%s\n' "$C_RED" "$C_RESET"; pause_prompt ;;
    esac
  done
}

menu_presets() {
  clear_screen
  printf '%s%s=== PRESETS PRONTOS ===%s\n\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
  printf '  1) Padrão clássico (original revisado)\n'
  printf '     x0=0 | P0=1 | Q=0.01 | R=0.1\n'
  printf '     %sBom ponto de partida para testes gerais.%s\n\n' "$C_DIM" "$C_RESET"

  printf '  2) Suavização forte (sensor muito ruidoso / sinal quase constante)\n'
  printf '     x0=AUTO | P0=1 | Q=0.0001 | R=1.0\n'
  printf '     %sRemove picos e ruído intenso; responde mais lentamente a mudanças.%s\n\n' "$C_DIM" "$C_RESET"

  printf '  3) Equilibrado (uso geral em sensores)\n'
  printf '     x0=AUTO | P0=1 | Q=0.01 | R=0.1\n'
  printf '     %sEquilíbrio entre redução de ruído e velocidade de acompanhamento.%s\n\n' "$C_DIM" "$C_RESET"

  printf '  4) Resposta rápida (sinal dinâmico / frequência ou leitura variável)\n'
  printf '     x0=AUTO | P0=1 | Q=0.5 | R=0.05\n'
  printf '     %sAcompanha variações rápidas com pouco atraso (menos suavização).%s\n\n' "$C_DIM" "$C_RESET"

  printf '  0) Voltar\n\n'
  printf 'Escolha um preset: '
  local opt
  IFS= read -r opt || return 0
  case "$opt" in
    1) AUTO_X0=0; X0="0"; P0="1"; Q="0.01";   R="0.1";  printf '%sPreset 1 aplicado.%s\n' "$C_GREEN" "$C_RESET" ;;
    2) AUTO_X0=1; X0="0"; P0="1"; Q="0.0001"; R="1.0";  printf '%sPreset 2 aplicado.%s\n' "$C_GREEN" "$C_RESET" ;;
    3) AUTO_X0=1; X0="0"; P0="1"; Q="0.01";   R="0.1";  printf '%sPreset 3 aplicado.%s\n' "$C_GREEN" "$C_RESET" ;;
    4) AUTO_X0=1; X0="0"; P0="1"; Q="0.5";    R="0.05"; printf '%sPreset 4 aplicado.%s\n' "$C_GREEN" "$C_RESET" ;;
    0|"") return 0 ;;
    *) printf '%sOpção inválida.%s\n' "$C_RED" "$C_RESET" ;;
  esac
  pause_prompt
}

menu_select_input() {
  clear_screen
  printf '%s%s=== SELECIONAR ENTRADA DE MEDIÇÕES ===%s\n\n' "$C_BOLD" "$C_CYAN" "$C_RESET"

  local files=()
  local f
  shopt -s nullglob
  for f in *.txt *.csv *.dat; do
    [[ -f "$f" ]] && files+=("$f")
  done
  shopt -u nullglob

  local i=1
  if (( ${#files[@]} > 0 )); then
    printf 'Arquivos encontrados na pasta atual:\n'
    for f in "${files[@]}"; do
      local cnt
      cnt="$(count_valid_measurements "$f")"
      printf '  %d) %s  %s(%s medições válidas)%s\n' "$i" "$f" "$C_DIM" "$cnt" "$C_RESET"
      ((i++))
    done
    printf '\n'
  else
    printf '%sNenhum arquivo .txt/.csv/.dat encontrado na pasta atual.%s\n\n' "$C_YELLOW" "$C_RESET"
  fi

  printf '  c) Informar caminho de outro arquivo\n'
  printf '  m) Digitar medições manualmente no terminal\n'
  printf '  0) Voltar\n\n'
  printf 'Escolha uma opção: '
  local choice
  IFS= read -r choice || return 0

  if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#files[@]} )); then
    INPUT_FILE="${files[$((choice - 1))]}"
    printf '%sArquivo selecionado: %s%s\n' "$C_GREEN" "$INPUT_FILE" "$C_RESET"
    pause_prompt
    return 0
  fi

  case "${choice,,}" in
    c)
      printf 'Digite o caminho do arquivo: '
      local path
      IFS= read -r path || return 0
      if [[ -f "$path" && -r "$path" ]]; then
        INPUT_FILE="$path"
        printf '%sArquivo selecionado: %s%s\n' "$C_GREEN" "$INPUT_FILE" "$C_RESET"
      else
        printf '%sArquivo não encontrado ou ilegível: %s%s\n' "$C_RED" "$path" "$C_RESET"
      fi
      pause_prompt
      ;;
    m)
      if [[ -z "$TMP_MANUAL" ]]; then
        TMP_MANUAL="$(mktemp)"
      else
        : > "$TMP_MANUAL"
      fi
      printf '\nDigite os valores de medição (um por linha ou separados por espaço).\n'
      printf 'Digite uma linha em branco ou "fim" para encerrar:\n'
      local line tok norm count=0
      while true; do
        printf '  Medição #%d: ' "$((count + 1))"
        IFS= read -r line || break
        [[ -z "$line" || "${line,,}" == "fim" ]] && break
        for tok in $line; do
          norm="$(normalize_number "$tok")"
          if is_number "$norm"; then
            printf '%s\n' "$norm" >> "$TMP_MANUAL"
            ((count++))
          else
            printf '  %sIgnorado (não numérico): %s%s\n' "$C_YELLOW" "$tok" "$C_RESET"
          fi
        done
      done
      if (( count > 0 )); then
        INPUT_FILE="$TMP_MANUAL"
        printf '%s%d medição(ões) carregada(s) manualmente.%s\n' "$C_GREEN" "$count" "$C_RESET"
      else
        printf '%sNenhuma medição válida foi inserida.%s\n' "$C_YELLOW" "$C_RESET"
      fi
      pause_prompt
      ;;
    0|"") return 0 ;;
    *)
      printf '%sOpção inválida.%s\n' "$C_RED" "$C_RESET"
      pause_prompt
      ;;
  esac
}

menu_show_help() {
  clear_screen
  cat <<EOF
${C_BOLD}${C_CYAN}=== AJUDA: COMO FUNCIONA O FILTRO DE KALMAN 1D ===${C_RESET}

O Filtro de Kalman combina duas fontes de informação — o modelo de predição
e a leitura ruidosa do sensor — ponderando cada uma pela sua incerteza.

${C_BOLD}Variáveis configuráveis:${C_RESET}
  • ${C_CYAN}x0 (Estimativa inicial)${C_RESET}: chute inicial do valor real antes da 1ª amostra.
    No modo ${C_GREEN}AUTO${C_RESET}, o filtro assume desconhecimento inicial (P0 -> ∞),
    adota x1 = z1 e P1 = R na 1ª medição, eliminando transientes iniciais.
  • ${C_CYAN}P0 (Incerteza inicial)${C_RESET}: variância do erro da estimativa inicial x0.
    Quanto maior P0, menos o filtro confia em x0 e mais rápido segue z.
  • ${C_CYAN}Q  (Ruído de processo)${C_RESET}: variância da mudança real do sinal entre passos.
    Q pequeno -> sinal quase constante (suavização forte).
    Q grande  -> sinal varia rápido (filtro reage rápido, suaviza menos).
  • ${C_CYAN}R  (Ruído de medição)${C_RESET}: variância do ruído do sensor (R = σ² do sensor).
    R grande  -> sensor ruidoso (filtro confia menos na leitura bruta).
    R pequeno -> sensor preciso (estimativa acompanha de perto z).

${C_BOLD}Equações usadas em cada passo k (versão revisada):${C_RESET}
  1) Predição:    x̂⁻_k  = x̂_{k-1}
                  P⁻_k  = P_{k-1} + Q
  2) Inovação:    y_k   = z_k - x̂⁻_k
  3) Ganho:       K_k   = P⁻_k / (P⁻_k + R)
  4) Estimativa:  x̂_k   = x̂⁻_k + K_k · y_k
  5) Incerteza:   P_k   = (1 - K_k)² · P⁻_k + K_k² · R   (Forma de Joseph)

${C_BOLD}Melhorias de precisão aplicadas:${C_RESET}
  • Ordem correta Predição -> Atualização (P_k reportado é a incerteza real
    após a medição, e Q entra já na predição do 1º passo).
  • Forma de Joseph na atualização de P_k (numericamente estável, P_k >= 0).
  • Algoritmo de Welford para média e desvio padrão sem erro de cancelamento.
  • Precisão interna ativa: ${PREC_LABEL} (com LC_NUMERIC=C).
  • Ignora linhas vazias e comentários (#) sem injetar zeros falsos.
EOF
  pause_prompt
}

menu_run_filter() {
  local export_mode="${1:-0}"
  clear_screen

  if [[ -z "$INPUT_FILE" || ! -r "$INPUT_FILE" ]]; then
    printf '%sNenhum arquivo de medidas válido selecionado.%s\n' "$C_RED" "$C_RESET"
    printf 'Use a opção 4 do menu para escolher um arquivo ou digitar medições.\n'
    pause_prompt
    return 1
  fi

  local csv_target=""
  if [[ "$export_mode" -eq 1 ]]; then
    printf '%s%s=== EXPORTAR RESULTADOS PARA CSV ===%s\n\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
    printf 'Nome do arquivo CSV de saída [resultado_kalman.csv]: '
    IFS= read -r csv_target || return 0
    [[ -z "$csv_target" ]] && csv_target="resultado_kalman.csv"
  fi

  printf '%s%s=== EXECUÇÃO DO FILTRO DE KALMAN 1D ===%s\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
  if [[ "$INPUT_FILE" == "$TMP_MANUAL" ]]; then
    printf 'Entrada: (medições digitadas manualmente)\n'
  else
    printf 'Entrada: %s\n' "$INPUT_FILE"
  fi
  if [[ "$AUTO_X0" -eq 1 ]]; then
    printf 'Parâmetros: x0=AUTO | Q=%s | R=%s | Precisão: %s\n' "$Q" "$R" "$PREC_LABEL"
  else
    printf 'Parâmetros: x0=%s | P0=%s | Q=%s | R=%s | Precisão: %s\n' "$X0" "$P0" "$Q" "$R" "$PREC_LABEL"
  fi

  # Aviso amigável caso todos os ruídos e incertezas sejam zero
  if [[ "$AUTO_X0" -eq 0 ]] && LC_NUMERIC=C awk -v p="$P0" -v q="$Q" 'BEGIN { exit !((p+0) == 0 && (q+0) == 0) }'; then
    printf '%sAviso: P0=0 e Q=0 fazem K=0 em todos os passos (a estimativa ficará travada em x0).%s\n' \
      "$C_YELLOW" "$C_RESET"
  fi

  run_kalman "$INPUT_FILE" "$csv_target" 1 || true
  pause_prompt
}

interactive_menu() {
  while true; do
    clear_screen
    local input_label="(nenhum selecionado)"
    if [[ -n "$INPUT_FILE" ]]; then
      if [[ "$INPUT_FILE" == "$TMP_MANUAL" ]]; then
        input_label="Entrada manual ($(count_valid_measurements "$INPUT_FILE") medições válidas)"
      elif [[ -r "$INPUT_FILE" ]]; then
        input_label="$INPUT_FILE ($(count_valid_measurements "$INPUT_FILE") medições válidas)"
      else
        input_label="$INPUT_FILE (arquivo não encontrado!)"
      fi
    fi

    printf '%s%s====================================================================%s\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
    printf '%s%s           FILTRO DE KALMAN 1D v%s - MENU INTERATIVO                %s\n' "$C_BOLD" "$C_CYAN" "$VERSION" "$C_RESET"
    printf '%s%s                        Criado por FelipePF                         %s\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
    printf '%s%s====================================================================%s\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
    printf '  Arquivo de entrada : %s%s%s\n' "$C_BOLD" "$input_label" "$C_RESET"
    printf '  Precisão interna   : %s\n' "$PREC_LABEL"
    printf '  Casas decimais     : %s\n' "$DECIMALS"
    printf '%s--------------------------------------------------------------------%s\n' "$C_DIM" "$C_RESET"
    printf '  %sPARÂMETROS ATUAIS:%s\n' "$C_BOLD" "$C_RESET"
    if [[ "$AUTO_X0" -eq 1 ]]; then
      printf '  [x0] Estimativa inicial : %s%-10s%s %s(usa 1ª medição z1; P1 = R)%s\n' \
        "$C_GREEN" "AUTO" "$C_RESET" "$C_DIM" "$C_RESET"
      printf '  [P0] Incerteza inicial  : %s%-10s%s %s(ignorado no modo x0=AUTO)%s\n' \
        "$C_DIM" "$P0" "$C_RESET" "$C_DIM" "$C_RESET"
    else
      printf '  [x0] Estimativa inicial : %s%-10s%s %s(valor inicial esperado do sinal)%s\n' \
        "$C_GREEN" "$X0" "$C_RESET" "$C_DIM" "$C_RESET"
      printf '  [P0] Incerteza inicial  : %s%-10s%s %s(confiança em x0; maior = confia menos)%s\n' \
        "$C_GREEN" "$P0" "$C_RESET" "$C_DIM" "$C_RESET"
    fi
    printf '  [Q ] Ruído de processo  : %s%-10s%s %s(variação esperada do sinal real)%s\n' \
      "$C_GREEN" "$Q" "$C_RESET" "$C_DIM" "$C_RESET"
    printf '  [R ] Ruído de medição   : %s%-10s%s %s(ruído/variância do sensor)%s\n' \
      "$C_GREEN" "$R" "$C_RESET" "$C_DIM" "$C_RESET"
    printf '%s====================================================================%s\n' "$C_CYAN" "$C_RESET"
    printf '  1) Alterar todos os parâmetros em sequência (com explicação)\n'
    printf '  2) Alterar um parâmetro específico (x0, P0, Q, R, decimais)\n'
    printf '  3) Aplicar preset pronto (suavização / equilibrado / dinâmico)\n'
    printf '  4) Selecionar arquivo de medidas ou digitar valores manualmente\n'
    printf '  5) %sExecutar Filtro de Kalman%s\n' "$C_BOLD$C_GREEN" "$C_RESET"
    printf '  6) Executar e exportar resultados para CSV\n'
    printf '  7) Ajuda – explicação das equações e variáveis\n'
    printf '  8) Restaurar valores padrão\n'
    printf '  0) Sair\n'
    printf '%s====================================================================%s\n' "$C_CYAN" "$C_RESET"
    printf 'Escolha uma opção: '

    local opt
    IFS= read -r opt || break
    case "$opt" in
      1) menu_edit_all ;;
      2) menu_edit_single ;;
      3) menu_presets ;;
      4) menu_select_input ;;
      5) menu_run_filter 0 ;;
      6) menu_run_filter 1 ;;
      7) menu_show_help ;;
      8)
        AUTO_X0="$DEFAULT_AUTO_X0"
        X0="$DEFAULT_X0"
        P0="$DEFAULT_P0"
        Q="$DEFAULT_Q"
        R="$DEFAULT_R"
        DECIMALS="$DEFAULT_DECIMALS"
        printf '\n%sValores padrão restaurados.%s\n' "$C_GREEN" "$C_RESET"
        pause_prompt
        ;;
      0|q|Q)
        printf 'Saindo.\n'
        break
        ;;
      *)
        printf '\n%sOpção inválida: %s%s\n' "$C_RED" "$opt" "$C_RESET"
        pause_prompt
        ;;
    esac
  done
}

# ==============================================================================
# Parsing de argumentos CLI e ponto de entrada
# ==============================================================================
parse_args() {
  while (( $# > 0 )); do
    case "$1" in
      -b|--batch)
        BATCH_MODE=1
        shift
        ;;
      -x|--x0)
        [[ $# -lt 2 ]] && { echo "Erro: falta valor para $1" >&2; exit 1; }
        if [[ "${2,,}" == "auto" ]]; then
          AUTO_X0=1
        else
          local norm
          norm="$(normalize_number "$2")"
          is_number "$norm" || { echo "Erro: x0 inválido: $2" >&2; exit 1; }
          AUTO_X0=0
          X0="$norm"
        fi
        shift 2
        ;;
      -p|--p0)
        [[ $# -lt 2 ]] && { echo "Erro: falta valor para $1" >&2; exit 1; }
        local norm
        norm="$(normalize_number "$2")"
        is_non_negative "$norm" || { echo "Erro: P0 inválido (>= 0): $2" >&2; exit 1; }
        P0="$norm"
        shift 2
        ;;
      -q|--q)
        [[ $# -lt 2 ]] && { echo "Erro: falta valor para $1" >&2; exit 1; }
        local norm
        norm="$(normalize_number "$2")"
        is_non_negative "$norm" || { echo "Erro: Q inválido (>= 0): $2" >&2; exit 1; }
        Q="$norm"
        shift 2
        ;;
      -r|--r)
        [[ $# -lt 2 ]] && { echo "Erro: falta valor para $1" >&2; exit 1; }
        local norm
        norm="$(normalize_number "$2")"
        is_non_negative "$norm" || { echo "Erro: R inválido (>= 0): $2" >&2; exit 1; }
        R="$norm"
        shift 2
        ;;
      -d|--decimals)
        [[ $# -lt 2 ]] && { echo "Erro: falta valor para $1" >&2; exit 1; }
        is_valid_decimals "$2" || { echo "Erro: decimals deve ser inteiro entre 1 e 15" >&2; exit 1; }
        DECIMALS="$2"
        shift 2
        ;;
      -o|--csv)
        [[ $# -lt 2 ]] && { echo "Erro: falta valor para $1" >&2; exit 1; }
        OUTPUT_CSV="$2"
        shift 2
        ;;
      -v|--version)
        printf 'Filtro de Kalman 1D v%s (Criado por FelipePF)\n' "$VERSION"
        exit 0
        ;;
      -h|--help)
        print_usage
        exit 0
        ;;
      --)
        shift
        [[ $# -gt 0 ]] && INPUT_FILE="$1"
        break
        ;;
      -*)
        if [[ "$1" == "-" ]]; then
          INPUT_FILE="-"
          BATCH_MODE=1
          shift
        else
          echo "Erro: opção desconhecida: $1" >&2
          print_usage >&2
          exit 1
        fi
        ;;
      *)
        INPUT_FILE="$1"
        shift
        ;;
    esac
  done
}

main() {
  parse_args "$@"

  # Se recebeu dados via pipe (STDIN não é terminal), ativa modo batch automaticamente
  if [[ ! -t 0 && -z "$INPUT_FILE" ]]; then
    INPUT_FILE="-"
    BATCH_MODE=1
  fi

  # Seleciona medidas.txt como padrão se existir
  if [[ -z "$INPUT_FILE" ]]; then
    if [[ -f "medidas.txt" ]]; then
      INPUT_FILE="medidas.txt"
    elif [[ -f "$SCRIPT_DIR/medidas.txt" ]]; then
      INPUT_FILE="$SCRIPT_DIR/medidas.txt"
    fi
  fi

  if [[ "$BATCH_MODE" -eq 1 ]]; then
    run_kalman "${INPUT_FILE:--}" "$OUTPUT_CSV" 1
  else
    interactive_menu
  fi
}

main "$@"
