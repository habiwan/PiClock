# log_motion

A lightweight Bash hook script triggered by **motionEye** whenever a motion event finishes. It records motion detections alongside the Raspberry Pi's CPU temperature into a local Dockerized MySQL/MariaDB database (`PiClock`) and optionally forwards the payload to a remote HTTPS ingest endpoint.

## Why This Exists

While video files capture visual evidence, structured event logs make it easy to query activity timelines, generate attendance or presence dashboards (such as `PiClock`), and monitor Raspberry Pi thermal health during periods of heavy motion processing.

## Prerequisites

1. **motionEye** installed and actively detecting motion.
2. **Docker** running a MySQL/MariaDB container (configured as `lamp-db` by default) with the target database (`PiClock`).
3. **Permissions:** The user running the `motionEye` service must have permission to execute `docker exec` (typically by adding the `motion` user to the `docker` group: `sudo usermod -aG docker motion` followed by restarting motionEye).

## Installation & Setup

### 1. Place and Make the Script Executable

Save the script to `/usr/local/bin/log_motion.sh` so it is globally accessible to system services:

```bash
sudo nano /usr/local/bin/log_motion.sh
```

Paste your script contents (updating `DB_PASS`, `CONTAINER_NAME`, or `INGEST_URL` as needed), save, and apply executable permissions:

```bash
sudo chmod +x /usr/local/bin/log_motion.sh
```

### 2. Configure motionEye Notifications

Hook the script directly into motionEye's web interface so it runs automatically after each motion event:

1. Open the **motionEye** web UI in your browser and click the **Settings** (wrench) icon for your camera.
2. Scroll down to the **Motion Notifications** section and expand it.
3. Under **Actions when motion has ended:**, toggle **Run A Command** to **ON**.
4. In the **Command** text field, enter:
   ```text
   /usr/local/bin/log_motion.sh
   ```
5. Click **Apply** at the top of the settings panel to save your changes.

*(Tip: Triggering on **motion has ended** rather than **started** ensures the command fires cleanly once the event wraps up, avoiding contention right as video encoding begins.)*

## How `log_motion.sh` Works

1. **CPU Temperature Telemetry (`get_pi_temp`):**
   * Reads the Pi's thermal sensor directly from `/sys/class/thermal/thermal_zone0/temp` (falling back to `lm-sensors` if unavailable) and formats it to one decimal place in Celsius.
2. **60-Second Debounce Protection:**
   * Checks `/tmp/last_motion_trigger_<UID>` against the current Unix epoch timestamp.
   * If a trigger was already logged within the last **60 seconds** (`DEBOUNCE_SECONDS=60`), the script exits silently—preventing rapid, consecutive motion bursts from flooding your database.
3. **Database Schema Initialization & Logging (`run_local_query`):**
   * Connects to the `lamp-db` Docker container via `docker exec` and executes an idempotent SQL block against the `PiClock` database:
     * Ensures the `names` and `times` tables exist (`CREATE TABLE IF NOT EXISTS`).
     * Registers the virtual sensor (`me001` / `zz_motion_sensor`) in `names` if it is not already present.
     * Inserts a new row into `times` recording the `UID`, current CPU `temp`, and host `timestamp`.
4. **Optional Remote HTTPS Ingest (`run_remote_ingest`):**
   * Formats a JSON payload (`uid`, `name`, `temp`, `timestamp`) ready to be sent via `curl` with Bearer token authentication once `INGEST_URL` and the `curl` block are uncommented.
