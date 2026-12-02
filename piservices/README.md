# PiClock Services (`piservices`)

This folder contains the background services, Docker configuration, and helper scripts required to run the **PiClock** ecosystem on a Raspberry Pi (`arm64`).

Originally prototyped across a separate Proxmox/Ubuntu VM using CSV files and `phpMyAdmin`, the entire stack has been modernized to run directly on a single Raspberry Pi using Docker (managed via Portainer), MySQL, and **Adminer** (which natively supports ARM64 architecture).

---

## Folder Contents

### 1. Docker & Web Stack (All-in-One Pi Setup)
You no longer need a separate server to host the web dashboard and database. Everything runs on the Pi via Docker:
* **`docker-compose.yml` & `Dockerfile`**: Defines the ARM64-compatible LAMP stack (`www` web server, `lamp-db` MySQL database, and `Adminer` for lightweight database management).
* **`stack.env.example`**: Template environment variables file for deploying the stack in Portainer or via CLI. Rename/copy to `.env` (or paste into Portainer's stack environment variables) and update your credentials before deploying.

### 2. MotionEye Security & Logging Scripts
Scripts designed to integrate with **motionEye** for off-site cloud backups and database event logging:
* **`motion_sync.sh`** *(see [`motion_sync.md`](./motion_sync.md))*: Runs via cron every minute to remux `.mkv` captures into browser-friendly `.mp4` files, enforce a 9 GB local storage cap, and sync footage to a Box cloud account via `rclone` so evidence survives even if the Pi is unplugged or destroyed.
* **`log_motion.sh`** *(see [`log_motion.md`](./log_motion.md))*: Triggered by motionEye when a motion event ends. Records the motion timestamp and Raspberry Pi CPU temperature into the `PiClock` MySQL container (`lamp-db`) with a 60-second debounce guard and optional remote HTTPS webhook support.

### 3. Systemd Services
Service unit files to manage background hardware listeners and LAN networking:
* **`clockpy.service`**: Keeps the Python NFC reader script active in memory so card scans are captured immediately and written to MySQL.
* **`avahi-alias.service`** *(Optional)*: Publishes a friendly mDNS hostname alias (such as `http://piclock.local` or `http://piclock`) on your local network while keeping your Pi's original hostname active.
* **`emptycards.service`** *(Legacy / Initial Setup)*: Used during initial setup to generate a baseline CSV of NFC card UIDs.
* **`nfc-sync.service`** *(Obsolete)*: Previously synced CSV files across a NAS and remote web server on every NFC swipe. Replaced by direct MySQL database writes.

### 4. Utilities
* **`test.sh`**: Helper script for local testing and verification during development.

---

## Quick Start Overview

1. **Install Docker & Portainer:** Set up Docker on your Raspberry Pi and deploy Portainer for easy stack management.
2. **Deploy the LAMP Stack:** Use `docker-compose.yml` and `stack.env.example` in Portainer to spin up the web app, MySQL (`lamp-db`), and Adminer.
3. **Enable Core Systemd Services:** Copy `clockpy.service` (and optionally `avahi-alias.service`) to `/etc/systemd/system/`, then enable and start them with `systemctl enable --now <service-name>`.
4. **Configure MotionEye Hooks (Optional):** Follow [`motion_sync.md`](./motion_sync.md) and [`log_motion.md`](./log_motion.md) to set up automated cloud video backups and database motion logging.
