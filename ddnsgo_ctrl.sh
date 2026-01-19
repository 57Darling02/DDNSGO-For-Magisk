#!/system/bin/sh
MODDIR=${0%/*}
PID_FILE="$MODDIR/ddns-go.pid"
LOG_FILE="$MODDIR/ddns-go.log"
ENV_FILE="$MODDIR/ddns-go.env"

# Status Codes
STATUS_NORMAL=0
STATUS_NOT_STARTED=1
STATUS_CRASHED=2
STATUS_PORT_OCCUPIED=3
STATUS_ZOMBIE=4
STATUS_PORT_MISMATCH=5

# Helper: Log to file
log_print() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $1" >> "$LOG_FILE"
}

# Helper: Debug print (only when status is NOT NORMAL)
# Uses CURRENT_STATUS global variable
debug_print() {
    # If CURRENT_STATUS is defined and NOT NORMAL (0), log detail
    if [ -n "$CURRENT_STATUS" ] && [ "$CURRENT_STATUS" -ne "$STATUS_NORMAL" ]; then
         echo "$(date '+%Y-%m-%d %H:%M:%S') [DEBUG] $1" >> "$LOG_FILE"
    fi
}

# Helper: Update Module Description
update_description() {
    description="$1"
    # Update module.prop in place
    sed -i "s/^description=.*/description=$description/g" "$MODDIR/module.prop"
}

# Helper: Safe Kill
# Uses su to kill process
safe_kill() {
    local pid="$1"
    if [ -n "$pid" ]; then
        # Try normal kill first
        su -c "kill $pid" 2>/dev/null
        sleep 1
        # Force kill if still exists
        if [ -d "/proc/$pid" ]; then
             su -c "kill -9 $pid" 2>/dev/null
        fi
    fi
}

# Helper: Get PID occupying a port
get_port_pid() {
    local port="$1"
    

    # 2. Use netstat with pure shell parsing (robust for Android)
    local netstat_raw=$(netstat -nlp 2>&1 | grep ":$port")
    
    if [ -z "$netstat_raw" ]; then
        debug_print "get_port_pid: netstat returned no lines for ':$port'"
        return
    fi

    debug_print "get_port_pid: netstat raw lines for ':$port':
$netstat_raw"

    # Filter strict match
    local netstat_target=$(echo "$netstat_raw" | grep -E ":$port[[:space:]]|:$port$")
    
    if [ -z "$netstat_target" ]; then
        debug_print "get_port_pid: regex ':$port[[:space:]]' matched nothing."
        return
    fi

    # Pure shell parsing to find PID/Name column
    # Iterate through lines
    local found_pid=""
    echo "$netstat_target" | while read -r line; do
        # Tokenize line
        set -- $line
        # Iterate tokens from end to start to find PID/Name
        # Usually the last column, e.g., "1001/ddns-go"
        for token in "$@"; do
             case "$token" in
                */*)
                    # Potential candidate: 1234/name
                    local possible_pid="${token%%/*}"
                    # Check if numeric
                    case "$possible_pid" in
                        ''|*[!0-9]*) continue ;;
                        *) 
                           echo "$possible_pid"
                           return 0
                           ;;
                    esac
                    ;;
             esac
        done
    done | head -n 1
}

# Load Configuration and Construct Arguments
load_config() {
    ARGS=""
    if [ -f "$ENV_FILE" ]; then
        . "$ENV_FILE"
    fi

    # LISTENING_ADDRESS
    if [ -n "$LISTENING_ADDRESS" ] && [ "$LISTENING_ADDRESS" != "0" ]; then
        ARGS="$ARGS -l $LISTENING_ADDRESS"
    fi

    # SYNC_INTERVAL
    if [ -n "$SYNC_INTERVAL" ] && [ "$SYNC_INTERVAL" != "0" ]; then
        ARGS="$ARGS -f $SYNC_INTERVAL"
    fi

    # CONFIG_FILE_PATH
    if [ -n "$CONFIG_FILE_PATH" ] && [ "$CONFIG_FILE_PATH" != "0" ]; then
        ARGS="$ARGS -c $CONFIG_FILE_PATH"
    else
        # Default config
        ARGS="$ARGS -c $MODDIR/ddns_go_config.yaml"
    fi

    # NO_WEB
    if [ -n "$NO_WEB" ] && [ "$NO_WEB" != "0" ]; then
        ARGS="$ARGS -noweb"
    fi

    # SKIP_VERIFY
    if [ -n "$SKIP_VERIFY" ] && [ "$SKIP_VERIFY" != "0" ]; then
        ARGS="$ARGS -skipVerify"
    fi
    
    # CACHE_TIMES
    if [ -n "$CACHE_TIMES" ] && [ "$CACHE_TIMES" != "0" ]; then
        ARGS="$ARGS -cacheTimes $CACHE_TIMES"
    fi

    # DNS_SERVER
    if [ -n "$DNS_SERVER" ] && [ "$DNS_SERVER" != "0" ]; then
        ARGS="$ARGS -dns $DNS_SERVER"
    fi

    # RESET_PASSWORD
    if [ -n "$RESET_PASSWORD" ] && [ "$RESET_PASSWORD" != "0" ]; then
        ARGS="$ARGS -resetPassword $RESET_PASSWORD"
    fi
}

# Start DDNS-Go
start_ddnsgo() {
    log_print "正在启动 ddns-go..."
    load_config
    
    # Clean up old process if any (just in case)
    if [ -f "$PID_FILE" ]; then
        old_pid=$(cat "$PID_FILE")
        if [ -d "/proc/$old_pid" ]; then
            safe_kill "$old_pid"
        fi
        # We only remove PID file here because we are about to start a new instance
        rm -f "$PID_FILE"
    fi
    
    # Ensure working directory
    cd "$MODDIR"
    
    
    # Start in background
    # Redirect output to LOG_FILE
    su -c "nohup ddns-go $ARGS >> \"$LOG_FILE\" 2>&1 &"
    # Wait a bit for the process to spawn and write PID
    sleep 1
    # We can't rely on $! after su. Let's find PID by name/args.
    PID=$(pgrep -f "ddns-go $ARGS" | head -n 1)
    if [ -z "$PID" ]; then
         PID=$(pgrep -x "ddns-go" | head -n 1)
    fi
    
    echo "$PID" > "$PID_FILE"
    log_print "ddns-go 启动成功, PID: $PID, 参数: $ARGS"
}

test_kill() {
    sleep 30 &
    test_pid=$!
    su -c "kill $test_pid" 2>/dev/null
    sleep 1
    if [ -d "/proc/$test_pid" ]; then
        log_print "kill:fail pid=$test_pid"
        safe_kill "$test_pid"
    else
        log_print "kill:ok"
    fi
}

test_tools() {
    if command -v lsof >/dev/null 2>&1; then
        log_print "lsof:ok"
    else
        log_print "lsof:missing"
    fi
    if command -v netstat >/dev/null 2>&1; then
        log_print "netstat:ok"
    else
        log_print "netstat:missing"
    fi
    if [ -n "$1" ]; then
        test_port="$1"
        test_port_pid=$(get_port_pid "$test_port")
        if [ -n "$test_port_pid" ]; then
            log_print "port:$test_port pid:$test_port_pid"
        else
            log_print "port:$test_port pid:none"
        fi
    else
        check_status
        if [ "$CURRENT_STATUS" = "$STATUS_NORMAL" ]; then
            test_port_pid=$(get_port_pid "$CURRENT_PORT")
            if [ -n "$test_port_pid" ]; then
                log_print "port:$CURRENT_PORT pid:$test_port_pid"
            else
                log_print "port:$CURRENT_PORT pid:none"
            fi
        else
            log_print "port:skip"
        fi
    fi
}

# Check Status
# Returns status code in global variable CURRENT_STATUS
# Also sets global variables: CURRENT_PORT, CURRENT_PID, PID_FILE_VAL, PORT_PID_VAL
check_status() {
    # 1. Read PID File
    PID_FILE_VAL=""
    [ -f "$PID_FILE" ] && PID_FILE_VAL=$(cat "$PID_FILE")
    
    # 2. Get Configured Port
    # Re-load config to catch changes? Maybe. But better to stick to loaded env.
    # For robustness, we re-parse env for port only? 
    # Or just rely on what was loaded? Let's re-source env to be safe if user changed it without restart.
    if [ -f "$ENV_FILE" ]; then
        # grep to extract LISTENING_ADDRESS directly to avoid re-running full logic
        # Or just use default logic
        L_ADDR=$(grep '^LISTENING_ADDRESS=' "$ENV_FILE" | cut -d'"' -f2)
    fi
    [ -z "$L_ADDR" ] && L_ADDR=":9876"
    
    CURRENT_PORT="9876"
    case "$L_ADDR" in
        *:*) CURRENT_PORT="${L_ADDR##*:}" ;;
        *) CURRENT_PORT="$L_ADDR" ;;
    esac
    
    # 3. Get PID occupying Port
    PORT_PID_VAL=$(get_port_pid "$CURRENT_PORT")
    
    debug_print "Check: PID_FILE_VAL=$PID_FILE_VAL, PORT_PID_VAL=$PORT_PID_VAL, CURRENT_PORT=$CURRENT_PORT"

    # Logic Check
    # 4. PID file exists, but process dead
    if [ -n "$PID_FILE_VAL" ] && [ ! -d "/proc/$PID_FILE_VAL" ]; then
        debug_print "Check: PID file exists ($PID_FILE_VAL) but /proc/$PID_FILE_VAL missing. -> CRASHED"
        rm -f "$PID_FILE"
        CURRENT_STATUS=$STATUS_CRASHED
        
    # 5. Normal: Port PID == PID file
    elif [ -n "$PORT_PID_VAL" ] && [ "$PORT_PID_VAL" = "$PID_FILE_VAL" ]; then
        CURRENT_STATUS=$STATUS_NORMAL
        CURRENT_PID=$PORT_PID_VAL
        
    # 7. Not Started: Both missing
    elif [ -z "$PORT_PID_VAL" ] && [ -z "$PID_FILE_VAL" ]; then
        debug_print "Check: Both PIDs missing. -> NOT_STARTED"
        CURRENT_STATUS=$STATUS_NOT_STARTED
        rm -f "$PID_FILE"
    # 6. Exceptions
    else
        if [ -n "$PORT_PID_VAL" ] && [ -z "$PID_FILE_VAL" ]; then
            debug_print "Check: Port occupied ($PORT_PID_VAL) but PID file missing. -> PORT_OCCUPIED"
            CURRENT_STATUS=$STATUS_PORT_OCCUPIED
        elif [ -z "$PORT_PID_VAL" ] && [ -n "$PID_FILE_VAL" ]; then
            debug_print "Check: PID file exists ($PID_FILE_VAL) but port not occupied. -> ZOMBIE"
            CURRENT_STATUS=$STATUS_ZOMBIE
        elif [ -n "$PORT_PID_VAL" ] && [ -n "$PID_FILE_VAL" ] && [ "$PORT_PID_VAL" != "$PID_FILE_VAL" ]; then
            debug_print "Check: Mismatch! Port PID ($PORT_PID_VAL) != PID file ($PID_FILE_VAL). -> MISMATCH"
            CURRENT_STATUS=$STATUS_PORT_MISMATCH
        else
             # Should not reach here
             CURRENT_STATUS=$STATUS_NOT_STARTED
        fi
    fi
}

# Handle Status
# Performs actions based on CURRENT_STATUS
handle_status() {
    case "$CURRENT_STATUS" in
        $STATUS_NORMAL)
            update_description "运行中 🟢 :$CURRENT_PORT"
            ;;
        $STATUS_NOT_STARTED)
            update_description "未启动 ⚪"
            log_print "服务未启动，正在尝试启动..."
            start_ddnsgo
            # 规避启动延迟导致的“服务假死”误判
            sleep 5
            ;;
        $STATUS_CRASHED)
            REASON="服务崩溃"
            update_description "故障ing 🔴 $REASON"
            log_print "检测到异常: $REASON"
            ;;
        $STATUS_PORT_OCCUPIED)
            REASON="端口被占用"
            update_description "故障ing 🔴 $REASON"
            log_print "检测到异常: $REASON"
            safe_kill "$PORT_PID_VAL"
            ;;
        $STATUS_ZOMBIE)
            REASON="服务假死"
            update_description "故障ing 🔴 $REASON"
            log_print "检测到异常: $REASON"
            # safe_kill "$PID_FILE_VAL"
            # PID file removal is handled by check_status in next loop if process is gone
            ;;
        $STATUS_PORT_MISMATCH)
            REASON="端口异常"
            update_description "故障ing 🔴 $REASON"
            log_print "检测到异常: $REASON"
            safe_kill "$PORT_PID_VAL"
            safe_kill "$PID_FILE_VAL"
            # PID file removal is handled by check_status in next loop if process is gone
            ;;
    esac
}

# Status Manager (Loop)
status_manager() {
    test_kill
    test_tools
    log_print "启动监控程序 (Status Manager)..."
    
    while true; do
        check_status
        handle_status
        sleep 10
    done
}

# Main Dispatch
case "$1" in
  start)
    start_ddnsgo
    ;;
  monitor)
    status_manager
    ;;
  test)
    test_kill
    test_tools "$2"
    ;;
  *)
    # Default behavior for service.sh
    # 1. Start
    start_ddnsgo
    # 2. Wait a bit
    sleep 2
    # 3. Monitor (Blocking)
    status_manager
    ;;
esac
