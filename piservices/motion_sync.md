# motion_sync

A lightweight Bash script designed for a Raspberry Pi and USB webcam setup running **motionEye**. It automatically converts, manages, and uploads security videos and snapshots to a **Box** cloud account every minute.

## Why This Exists

A knowledgeable intruder might attempt to bypass a local security camera system by cutting main power to the premises, unplugging the Raspberry Pi, disconnecting the USB webcam, or severing the network cable. 

By pairing a Raspberry Pi and router with an Uninterruptible Power Supply (UPS) and running this script every minute, captured footage is continuously pushed off-site to the cloud—ensuring evidence is preserved even if the local hardware is destroyed or stolen during a break-in.

### Tech Stack Choices
* **motionEye:** Open-source, free, and lightweight enough to run smoothly on a Raspberry Pi.
* **Box:** The free tier provides 10 GB of cloud storage, which is plenty for rolling motion-triggered captures.
* **Raspberry Pi + USB Webcam:** Affordable, low-power hardware with built-in Wi-Fi, Ethernet, and USB support.

---

## Prerequisites

1. **motionEye** installed and configured to save media to `/var/lib/motioneye`.
2. **FFmpeg** installed (used for fast lossless remuxing of `.mkv` files to `.mp4`).
3. **rclone** installed and configured with a remote named `box` (see the [rclone Box documentation](https://rclone.org/box/) for setup instructions). *Tip: Dedicate a fresh free Box account solely to this camera system so the 9 GB rolling cap doesn't collide with personal files.*

---

## Getting Started

### 1. Create the Systemd Service for Box
To keep your Box mount available and automatically recover from network drops, create a user-level systemd service:

```bash
mkdir -p ~/.config/systemd/user
nano ~/.config/systemd/user/rclone-box.service
```

Paste the following configuration:

```ini
[Unit]
Description=Rclone Box Mount
Documentation=man:rclone(1)
After=network-online.target
Wants=network-online.target

[Service]
Type=notify
ExecStart=/usr/bin/rclone mount box: %h/box \
  --config %h/.config/rclone/rclone.conf \
  --vfs-cache-mode full \
  --vfs-cache-max-size 10G \
  --vfs-cache-max-age 24h \
  --dir-cache-time 72h \
  --allow-other \
  --umask 022
ExecStop=/bin/fusermount -u %h/box
Restart=on-failure
RestartSec=10s

[Install]
WantedBy=default.target
```

Enable and start the service:

```bash
systemctl --user daemon-reload
systemctl --user enable --now rclone-box.service
```

### 2. Install the Script
Save `motion_sync.sh` to your home directory (or preferred scripts folder) and make it executable:

```bash
chmod +x ~/motion_sync.sh
```

*(Note: Ensure the `LOCAL_DIR`, `RCLONE_TARGET`, and `MAX_SIZE_KB` variables at the top of `motion_sync.sh` match your setup.)*

### 3. Schedule Cron Jobs
Add two entries to your crontab: one to prevent Box's OAuth refresh token from expiring during quiet periods, and another to run the sync script every minute.

```bash
crontab -e
```

Add the following lines (replace `<username>` with your actual Pi username):

```cron
# Keep Box OAuth token alive (runs weekly every Sunday at 3:00 AM)
0 3 * * 0 /usr/bin/rclone lsd box: >/dev/null 2>&1

# Sync motion recordings and run housekeeping every minute
* * * * * /home/<username>/motion_sync.sh >/dev/null 2>&1
```

---

## How `motion_sync.sh` Works

Every time the script executes, it performs the following steps in order:

1. **Log Management & Concurrency Lock:**
   * Creates `/home/$USER/logs` if it doesn't already exist.
   * Checks `/home/$USER/logs/motion_sync.log` and trims it to the last 500 lines if it exceeds **5 MB**, preventing the SD card from filling up with text logs.
   * Uses `flock` on `/tmp/sync_motion.lock` to ensure only one instance of the script runs at a time (preventing overlap if a large video upload takes longer than 60 seconds).

2. **Remux MKV to MP4:**
   * Scans `/var/lib/motioneye` for `.mkv` recordings and losslessly remuxes them into `.mp4` (`-c copy -movflags +faststart`) using `ffmpeg` so they play natively in the motionEye web interface and mobile browsers.
   * Deletes the original `.mkv` upon success and renames any associated `.thumb` or `.jpg` files to match the new `.mp4` filename.

3. **Local Disk Cleanup (9 GB Cap):**
   * Checks total disk usage in `/var/lib/motioneye`.
   * If usage exceeds **9 GB** (`9437184 KB`—leaving a 1 GB safety buffer under Box's 10 GB free limit), it purges the oldest `.mp4`, `.thumb`, and `.jpg` files until storage drops back below the threshold.
   * Removes any empty date subdirectories left behind.

4. **Cloud Sync to Box:**
   * Runs `rclone sync` to mirror `/var/lib/motioneye` to `box:MotionEye` using 8 parallel transfers.
   * Because `rclone sync` mirrors the local directory state, any old footage purged locally in Step 3 is automatically deleted from Box as well, keeping your cloud storage permanently capped at 9 GB.
