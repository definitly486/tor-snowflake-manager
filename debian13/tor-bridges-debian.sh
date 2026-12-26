
#!/bin/sh
set -eu

# ============================================================
# Tor Snowflake для Debian 13
# Управление через tmux
# ============================================================

TMUX_SESSION="tor-snowflake"

SOCKS_HOST="127.0.0.1"
SOCKS_PORT="19050"

CONFIG_DIR="$HOME/.config/tor-snowflake"
STATE_DIR="$HOME/.local/share/tor-snowflake"
DATA_DIR="$STATE_DIR/data"
PT_DIR="$STATE_DIR/pluggable_transports"

TORRC="$CONFIG_DIR/torrc"
WORKING_TORRC="$CONFIG_DIR/torrc.working"
LOG_FILE="$STATE_DIR/tor.log"
PID_FILE="$STATE_DIR/tor.pid"

SOURCE_DIR="$STATE_DIR/source"
SNOWFLAKE_BIN="$PT_DIR/snowflake-client"

BOOTSTRAP_TIMEOUT=900
CHECK_INTERVAL=60
FAIL_LIMIT=3

# ============================================================
# Цвета и сообщения
# ============================================================

info() {
    printf '\033[1;32m[INFO]\033[0m %s\n' "$*"
}

warn() {
    printf '\033[1;33m[WARN]\033[0m %s\n' "$*"
}

error() {
    printf '\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2
}

# ============================================================
# Запуск и подключение через tmux
# ============================================================

if [ "${1:-}" != "--inside-tmux" ]; then

    TMUX_BIN="$(command -v tmux 2>/dev/null || true)"

    if [ -z "$TMUX_BIN" ]; then
        error "Не найден tmux."
        echo "Установи: sudo apt install tmux"
        exit 1
    fi

    SCRIPT_PATH="$(realpath "$0")"

    # Экранирование пути для команды tmux.
    shell_quote() {
        printf "'"
        printf '%s' "$1" | sed "s/'/'\\\\''/g"
        printf "'"
    }

    session_alive() {
        "$TMUX_BIN" has-session -t "$TMUX_SESSION" 2>/dev/null || return 1

        "$TMUX_BIN" list-panes -t "$TMUX_SESSION" \
            -F '#{pane_dead}' 2>/dev/null | grep -qx '0'
    }

    # --------------------------------------------------------
    # Фоновый запуск
    # --------------------------------------------------------

    if [ "${1:-}" = "--daemon" ]; then

        DAEMON_MODE="${2:-1}"

        case "$DAEMON_MODE" in
            1|2) ;;
            *)
                error "Допустимые режимы: 1 или 2."
                exit 1
                ;;
        esac

        if "$TMUX_BIN" has-session -t "$TMUX_SESSION" 2>/dev/null; then
            if session_alive; then
                info "Сессия Tor Snowflake уже существует."
                echo "Подключение:"
                echo "tmux attach -t $TMUX_SESSION"
                exit 0
            fi

            warn "Старая сессия завершилась. Пересоздаю."
            "$TMUX_BIN" kill-session -t "$TMUX_SESSION" 2>/dev/null || true
        fi

        TMUX_COMMAND="exec /bin/sh $(shell_quote "$SCRIPT_PATH") --inside-tmux $DAEMON_MODE"

        "$TMUX_BIN" new-session -d \
            -s "$TMUX_SESSION" \
            "$TMUX_COMMAND"

        # Сохраняем вывод даже при ошибке запуска, чтобы GUI мог показать причину.
        "$TMUX_BIN" set-option -t "$TMUX_SESSION" remain-on-exit on 2>/dev/null || true

        info "Tor Snowflake запущен в фоне."
        echo "Подключение:"
        echo "tmux attach -t $TMUX_SESSION"
        exit 0
    fi

    # --------------------------------------------------------
    # Обычный запуск
    # --------------------------------------------------------

    if "$TMUX_BIN" has-session -t "$TMUX_SESSION" 2>/dev/null; then
        if session_alive; then
            exec "$TMUX_BIN" attach-session -t "$TMUX_SESSION"
        fi

        warn "Старая сессия завершилась. Пересоздаю."
        "$TMUX_BIN" kill-session -t "$TMUX_SESSION" 2>/dev/null || true
    fi

    TMUX_COMMAND="exec /bin/sh $(shell_quote "$SCRIPT_PATH") --inside-tmux"

    exec "$TMUX_BIN" new-session \
        -s "$TMUX_SESSION" \
        "$TMUX_COMMAND"
fi

# Удаляем служебный аргумент.
shift

# ============================================================
# Проверки
# ============================================================

if [ "$(id -u)" -eq 0 ]; then
    error "Не запускай скрипт от root."
    exit 1
fi

TOR_BIN="$(command -v tor 2>/dev/null || true)"
CURL_BIN="$(command -v curl 2>/dev/null || true)"

if [ -z "$TOR_BIN" ]; then
    error "Не найден tor. Установи: sudo apt install tor"
    exit 1
fi

if [ -z "$CURL_BIN" ]; then
    error "Не найден curl."
    exit 1
fi

mkdir -p "$CONFIG_DIR" "$STATE_DIR" "$DATA_DIR" "$PT_DIR"

# ============================================================
# Выбор Snowflake Client
# ============================================================

SNOWFLAKE_MODE="${1:-}"

if [ -z "$SNOWFLAKE_MODE" ]; then
    echo
    echo "Выбери Snowflake Client:"
    echo "  1) Использовать собранную скриптом версию"
    echo "  2) Использовать системную версию (snowflake-client)"
    printf "Твой выбор [1/2]: "
    read -r SNOWFLAKE_MODE
fi

case "$SNOWFLAKE_MODE" in
    1)
        info "Выбран Snowflake Client из исходников."

        if [ ! -x "$SNOWFLAKE_BIN" ]; then

            GIT_BIN="$(command -v git 2>/dev/null || true)"
            GO_BIN="$(command -v go 2>/dev/null || true)"

            if [ -z "$GIT_BIN" ] || [ -z "$GO_BIN" ]; then
                error "Для сборки необходимы git и go."
                echo "Установи: sudo apt install git golang-go"
                exit 1
            fi

            if [ ! -d "$SOURCE_DIR/.git" ]; then
                rm -rf "$SOURCE_DIR"

                "$GIT_BIN" clone --depth 1 \
                    https://github.com/keroserene/snowflake.git \
                    "$SOURCE_DIR"
            fi

            cd "$SOURCE_DIR/client"

            "$GO_BIN" get golang.org/x/net@v0.33.0

            mkdir -p "$PT_DIR"

            "$GO_BIN" build \
                -trimpath \
                -ldflags="-s -w" \
                -o "$SNOWFLAKE_BIN" .

            chmod +x "$SNOWFLAKE_BIN"
        fi

        [ -x "$SNOWFLAKE_BIN" ] || {
            error "Не удалось подготовить Snowflake Client."
            exit 1
        }
        ;;

    2)
        info "Выбран системный Snowflake Client."

        SNOWFLAKE_BIN="$(command -v snowflake-client 2>/dev/null || true)"

        if [ -z "$SNOWFLAKE_BIN" ]; then
            error "Не найден snowflake-client."
            echo "Установи системную версию или выбери режим 1."
            exit 1
        fi
        ;;

    *)
        error "Неверный выбор. Допустимые значения: 1 или 2."
        exit 1
        ;;
esac

info "Snowflake Client: $SNOWFLAKE_BIN"

# ============================================================
# Формирование конфигурации Tor
# ============================================================

create_torrc() {
    cat > "$TORRC" <<EOF
UseBridges 1

ClientTransportPlugin snowflake exec $SNOWFLAKE_BIN -log snowflake-client.log -log-to-state-dir

Bridge snowflake 192.0.2.3:80 2B280B23E1107BB62ABFC40DDCC8824814F80A72 fingerprint=2B280B23E1107BB62ABFC40DDCC8824814F80A72 url=https://1098762253.rsc.cdn77.org front=www.phpmyadmin.net ice=stun:stun.bethesda.net:3478 utls-imitate=hellorandomizedalpn

DataDirectory $DATA_DIR
SocksPort $SOCKS_HOST:$SOCKS_PORT
SafeLogging 1
RunAsDaemon 0
Log info stdout
EOF
}

info "Создаю конфигурацию Tor..."

create_torrc

if ! "$TOR_BIN" --verify-config -f "$TORRC" >/dev/null 2>&1; then

    error "Новая конфигурация Tor не прошла проверку."

    if [ -f "$WORKING_TORRC" ]; then
        warn "Восстанавливаю предыдущую рабочую конфигурацию."

        cp "$WORKING_TORRC" "$TORRC"

        if ! "$TOR_BIN" --verify-config -f "$TORRC" >/dev/null 2>&1; then
            error "Резервная конфигурация также не прошла проверку."
            exit 1
        fi
    else
        error "Рабочей резервной конфигурации нет."
        exit 1
    fi
fi

# ============================================================
# Управление процессом Tor
# ============================================================

TOR_PID=""

stop_tor() {
    if [ -n "${TOR_PID:-}" ]; then
        if kill -0 "$TOR_PID" 2>/dev/null; then
            info "Останавливаю принадлежащий этой сессии Tor (PID $TOR_PID)..."
            kill -TERM "$TOR_PID" 2>/dev/null || true

            COUNT=0
            while [ "$COUNT" -lt 10 ]; do
                # На FreeBSD завершившийся дочерний процесс может оставаться
                # zombie до wait; состояние Z означает, что Tor уже завершился.
                PROC_STATE="$(ps -o state= -p "$TOR_PID" 2>/dev/null | tr -d '[:space:]' || true)"
                case "$PROC_STATE" in
                    ""|Z|Z*) break ;;
                esac
                sleep 1
                COUNT=$((COUNT + 1))
            done

            PROC_STATE="$(ps -o state= -p "$TOR_PID" 2>/dev/null | tr -d '[:space:]' || true)"
            case "$PROC_STATE" in
                ""|Z|Z*) ;;
                *)
                    warn "Tor не завершился штатно; отправляю SIGKILL только своему дочернему процессу."
                    kill -KILL "$TOR_PID" 2>/dev/null || true
                    ;;
            esac
            wait "$TOR_PID" 2>/dev/null || true
        fi
    fi

    if [ -n "${TOR_PID:-}" ] && [ -f "$PID_FILE" ] && [ "$(cat "$PID_FILE" 2>/dev/null || true)" = "$TOR_PID" ]; then
        rm -f "$PID_FILE"
    fi
    TOR_PID=""
    info "Tor остановлен."
}

cleanup() {
    stop_tor
}

trap cleanup EXIT
trap 'exit 0' INT TERM HUP

# ============================================================
# Проверка SOCKS5 и выхода через Tor
# ============================================================

check_proxy() {
    RESPONSE="$(
        "$CURL_BIN" \
            --silent \
            --show-error \
            --noproxy "" \
            --socks5-hostname "$SOCKS_HOST:$SOCKS_PORT" \
            --connect-timeout 15 \
            --max-time 30 \
            https://check.torproject.org/api/ip 2>/dev/null || true
    )"

    printf '%s\n' "$RESPONSE" |
        grep -Eq '"IsTor"[[:space:]]*:[[:space:]]*true'
}

# ============================================================
# Запуск Tor
# ============================================================

start_tor() {
    # Не запускаем второй Tor, если SOCKS-порт уже занят.
    # Чужие процессы не завершаем: сообщаем PID/команду и выходим.
    PORT_INFO="$(ss -H -ltnp "sport = :$SOCKS_PORT" 2>/dev/null || true)"
    PORT_USERS="$(printf '%s\n' "$PORT_INFO" | awk 'NR > 1 && NF { print }')"

    if [ -n "$PORT_USERS" ]; then
        error "Порт $SOCKS_HOST:$SOCKS_PORT уже занят. Новый Tor запускать нельзя."
        printf '%s\n' "$PORT_INFO"
        error "Останови именно этот экземпляр Tor или освободи порт, затем запусти приложение снова."
        return 1
    fi

    # PID-файл мог остаться после аварийного завершения. Не используем
    # его для отправки сигналов: управляем только дочерним процессом ниже.
    rm -f "$PID_FILE"
    info "Запускаю Tor..."
    : > "$LOG_FILE"

    "$TOR_BIN" -f "$TORRC" >> "$LOG_FILE" 2>&1 &
    TOR_PID=$!
    printf '%s\n' "$TOR_PID" > "$PID_FILE"

    info "Tor PID: $TOR_PID"

    # Даём Tor время открыть listener и сразу выявляем bind-конфликт.
    sleep 2
    if ! kill -0 "$TOR_PID" 2>/dev/null; then
        wait "$TOR_PID" 2>/dev/null || true
        TOR_PID=""
        rm -f "$PID_FILE"
        error "Tor завершился сразу после запуска. Последние строки журнала:"
        tail -n 20 "$LOG_FILE" >&2 || true
        return 1
    fi
}

# ============================================================
# Ожидание Bootstrap 100%
# ============================================================

wait_bootstrap() {
    info "Ожидаю подключения Snowflake..."

    ELAPSED=0
    LAST_BOOTSTRAP=""

    while [ "$ELAPSED" -lt "$BOOTSTRAP_TIMEOUT" ]; do

        # Tor пишет Bootstrap в отдельный tor.log. Передаём только новую
        # последнюю строку в tmux, чтобы GUI мог показать реальный прогресс.
        BOOTSTRAP_LINE="$(grep -E 'Bootstrapped [0-9]+%' "$LOG_FILE" 2>/dev/null | tail -n 1 || true)"
        if [ -n "$BOOTSTRAP_LINE" ] && [ "$BOOTSTRAP_LINE" != "$LAST_BOOTSTRAP" ]; then
            info "$BOOTSTRAP_LINE"
            LAST_BOOTSTRAP="$BOOTSTRAP_LINE"
        fi

        if grep -Eq 'Address already in use|Failed to bind one of the listener ports' "$LOG_FILE"; then
            error "Tor не смог открыть SOCKS-порт $SOCKS_HOST:$SOCKS_PORT: порт занят."
            return 2
        fi

        if ! kill -0 "$TOR_PID" 2>/dev/null; then
            error "Процесс Tor завершился."
            tail -n 20 "$LOG_FILE" >&2 || true
            return 1
        fi

        if grep -q 'Bootstrapped 100% (done)' "$LOG_FILE"; then
            info "Tor Bootstrap 100%."
            return 0
        fi

        sleep 5
        ELAPSED=$((ELAPSED + 5))
    done

    error "Истекло время ожидания Bootstrap."
    return 1
}

# ============================================================
# Основной цикл подключения и переподключения
# ============================================================

info "Tor Snowflake запущен."
info "SOCKS5: $SOCKS_HOST:$SOCKS_PORT"
echo

while :; do

    if ! start_tor; then
        error "Запуск остановлен. Исправь причину ошибки и запусти приложение снова."
        exit 1
    fi

    if wait_bootstrap; then
        BOOTSTRAP_RESULT=0
    else
        BOOTSTRAP_RESULT=$?
        stop_tor
        if [ "$BOOTSTRAP_RESULT" -eq 2 ]; then
            error "Обнаружен конфликт SOCKS-порта. Автоматические повторы отключены."
            exit 1
        fi
        warn "Повторный запуск через 15 секунд..."
        sleep 15
        continue
    fi

    info "Проверяю выход через Tor..."

    CONNECTED=0
    ATTEMPT=1

    while [ "$ATTEMPT" -le 3 ]; do

        if check_proxy; then
            CONNECTED=1
            break
        fi

        warn "Проверка SOCKS5 не удалась ($ATTEMPT/3)."

        ATTEMPT=$((ATTEMPT + 1))
        sleep 10
    done

    if [ "$CONNECTED" -ne 1 ]; then
        error "Не удалось подтвердить выход через Tor."

        stop_tor
        sleep 15
        continue
    fi

    info "Подключение через Tor успешно."
    info "Сохраняю рабочую конфигурацию."

    cp "$TORRC" "$WORKING_TORRC"

    FAIL_COUNT=0

    # --------------------------------------------------------
    # Контроль соединения
    # --------------------------------------------------------

    while :; do

        sleep "$CHECK_INTERVAL"

        if ! kill -0 "$TOR_PID" 2>/dev/null; then
            warn "Процесс Tor завершился."
            break
        fi

        if check_proxy; then
            FAIL_COUNT=0
            info "Tor работает. SOCKS5 доступен."
        else
            FAIL_COUNT=$((FAIL_COUNT + 1))

            warn "Проверка соединения не удалась ($FAIL_COUNT/$FAIL_LIMIT)."

            if [ "$FAIL_COUNT" -ge "$FAIL_LIMIT" ]; then
                error "Соединение потеряно. Перезапускаю Tor."
                break
            fi
        fi
    done

    stop_tor

    info "Повторное подключение через 15 секунд..."
    sleep 15
done
