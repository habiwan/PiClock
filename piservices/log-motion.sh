#!/bin/bash

# Local container configuration
CONTAINER_NAME="lamp-db"
DB_NAME="PiClock"
DB_USER="root"
DB_PASS="rootpassword"

# Remote HTTPS ingest endpoint configuration
INGEST_URL=""
INGEST_TOKEN="ee555d7ecaa6c16238982f678b10aeaebb1052d651eb4957dda3e1de71490df7"
SENSOR_UID="me001"
SENSOR_NAME="zz_motion_sensor"

get_pi_temp() {
    local temp_c=""
    if [[ -r /sys/class/thermal/thermal_zone0/temp ]]; then
        temp_c=$(awk '{printf "%.1f", $1 / 1000}' /sys/class/thermal/thermal_zone0/temp)
    elif command -v sensors >/dev/null 2>&1; then
        temp_c=$(sensors | awk '/^cpu_thermal-virtual-0/ {found=1; next} found && /temp1:/ {gsub(/[+°C]/, "", $2); printf "%.1f", $2; exit}')
    fi

    if [[ -n "$temp_c" ]]; then
        printf '%s' "$temp_c"
    else
        printf 'XX.X'
    fi
}

SENSOR_TEMP=$(get_pi_temp)

# --- Debounce Logic ---
DEBOUNCE_FILE="/tmp/last_motion_trigger_${UID}"
DEBOUNCE_SECONDS=60
CURRENT_EPOCH=$(date +%s)

# Check if the debounce file exists
if [[ -f "$DEBOUNCE_FILE" ]]; then
    LAST_EPOCH=$(cat "$DEBOUNCE_FILE")
    TIME_DIFF=$((CURRENT_EPOCH - LAST_EPOCH))

    # If less than 60 seconds have passed, exit silently without logging
    if [[ "$TIME_DIFF" -lt "$DEBOUNCE_SECONDS" ]]; then
        exit 0
    fi
fi

# Update the debounce file with the new trigger time
echo "$CURRENT_EPOCH" > "$DEBOUNCE_FILE"
# ----------------------

# Get the current time from the Pi host (Europe/London)
CURRENT_TIME=$(date '+%Y-%m-%d %H:%M:%S')

# SQL Logic
QUERY="
CREATE TABLE IF NOT EXISTS names (
    id INT AUTO_INCREMENT PRIMARY KEY,
    CardID VARCHAR(12) NOT NULL UNIQUE,
    name VARCHAR(100) DEFAULT NULL
);

CREATE TABLE IF NOT EXISTS times (
    UID VARCHAR(12) NOT NULL,
    temp FLOAT,
    timestamp DATETIME
);

/* Insert the motion sensor into names ONLY if it doesn't already exist */
INSERT INTO names (CardID, name)
SELECT '$SENSOR_UID', '$SENSOR_NAME' FROM DUAL
WHERE NOT EXISTS (
    SELECT 1 FROM names WHERE CardID = '$SENSOR_UID'
);

/* Always log the time entry */
INSERT INTO times (UID, temp, timestamp) VALUES ('$SENSOR_UID', $SENSOR_TEMP, '$CURRENT_TIME');
"

run_local_query() {
    docker exec -e MYSQL_PWD="$DB_PASS" "$CONTAINER_NAME" \
        mysql -u"$DB_USER" "$DB_NAME" -e "$QUERY"
}

run_remote_ingest() {
    PAYLOAD=$(printf '{"uid":"%s","name":"%s","temp":%s,"timestamp":"%s"}' \
        "$SENSOR_UID" "$SENSOR_NAME" "$SENSOR_TEMP" "$CURRENT_TIME")

#    curl -fsS -X POST "$INGEST_URL" \
#        -H "Content-Type: application/json" \
#        -H "Authorization: Bearer $INGEST_TOKEN" \
#        --data "$PAYLOAD" >/dev/null
}

# Execute on local container
if ! run_local_query; then
    echo "Warning: local MySQL update failed for container $CONTAINER_NAME" >&2
fi

# Execute via remote HTTPS endpoint
if ! run_remote_ingest; then
    echo "Warning: remote ingest failed for $INGEST_URL" >&2
fi
