# R216-Z: unattended 4G modem with Home Assistant monitoring

Fork of [cosote/R216-Z](https://github.com/cosote/R216-Z) for a Vodafone R216-Z (ZTE MF910) that runs
unattended in a place that is hard to reach: an underground garage, providing internet to a single
device (an EV wallbox) on a small data plan. The original reconnect patch is kept; on top of it:

- **macOS installer** (`R216-Z_patch_macos.sh`), equivalent to the Windows `.bat`
- **Home Assistant monitoring**: the modem pushes its status to a webhook every few minutes
  (signal, band, cell, traffic, battery, temperatures, connected clients and their connections)
- **Notifications** (reboots, forwarded SMS, command replies) through Home Assistant, e.g. to WhatsApp
- **SMS commands**, including **remote updates and one-off scripts** that need no USB access,
  with hash verification and automatic rollback
- Fixes and hardening of the reconnect loop (see [Changes to the reconnect script](#changes-to-the-reconnect-script))

## Acknowledgements

All of this stands on the work of **[cosote](https://github.com/cosote)**, who found a way to make the
R216-Z reconnect by itself after a reboot or a resume from sleep (a bug of the stock firmware that
makes the device useless when nobody is around to press a button), and then kept improving it: the
reboot when internet is gone, the APN database update, SMS to email forwarding, and the lessons
learned from a dead battery after years on power. The original README, with its credits to
umbe1987 (Linux script), fazio91 (reconnect/reboot fix) and 1ras (APN database patch), is kept in
full at the end of this file. Thank you!

## Why these changes

The modem sits in an underground garage and does one job: keeping an EV wallbox connected to its
cloud, on a 1 GB/month SIM. Going to the garage, unplugging the modem and bringing it to a computer
is the expensive operation, so every change aims at knowing what happens and acting on it from home.

| Need | What was added |
|---|---|
| **Remote monitoring**: know at any time whether the modem is alive, connected and healthy, without going to the garage; the device is behind CGNAT and cannot be reached | Status pushed by the modem to Home Assistant every 5 minutes, online/offline and reboot alerts, notifications to the phone ([screenshots](#screenshots)) |
| The modem was sometimes **found off** | Battery level and charging flag, reboot reason kept across reboots; fixed the daily reboot that fired ~5 minutes after every boot without network time; learned that dark LEDs mean power saving, not off |
| Stay well **below the data plan** | Traffic since boot and per plan period, monthly projection, notification backoff and rate limit, measured and reduced size of each push |
| **Weak signal** underground | History of RSRP/RSRQ/SNR, band and cell, to compare positions and antennas with data instead of guesses |
| The **wallbox often went offline** while the modem was fine | Connected clients and their open connections in every push; TCP reset for connections killed by a mobile reconnect; DNS cache reload; `WIFI` command to force clients to reconnect |
| **Maintenance without USB** | SMS commands, `UPDATE` with hash check and automatic rollback, `RUN` for one-off diagnostics with the output sent back |
| A **Mac** instead of Windows | macOS installer and helpers |
| Less exposed device | SSH closed by default, SMS commands bound to PIN and allowed numbers, secrets and personal settings outside git |

**Branches**: `main` is this version; `master` mirrors the original project; `pr/*` branches hold
single changes proposed upstream.

The device is behind the operator's CGNAT, so nothing can connect to it: everything is initiated by
the modem (HTTPS pushes) or by SMS.

```
            HTTPS push every 5 min (status)             ┌──────────────────────┐
 ┌─────────┐ ──────────────────────────────────────────▶│ Home Assistant       │──▶ dashboard, alerts
 │ R216-Z  │  HTTPS push (notifications, "_evt" webhook)│ webhook + /local/    │──▶ WhatsApp / notify
 │ modem   │ ──────────────────────────────────────────▶│                      │
 │         │ ◀───── downloads update.sh / run.sh ───────│ /local/r216z/        │◀── publish_update.sh
 └─────────┘                                            └──────────────────────┘      (from the computer)
      ▲  "PIN UPDATE <sha256>" / "PIN RUN <sha256>" / "PIN STATUS" ...
      └──────────────────────────── SMS from the allowed phone number
```

## Files

| File (in `R216-Z_patch/`) | Runs on | Purpose |
|---|---|---|
| `R216-Z_patch_macos.sh` | computer | Installer: enables ADB, pushes the scripts, writes `/etc/ppp_reconnect.conf`, optional APN and battery-watchdog changes |
| `ppp_reconnect.sh` | modem | Main loop: reconnects, reboots when internet is gone, SMS polling, Home Assistant pushes |
| `ha_push.sh` | modem | Status push to the Home Assistant webhook, and notification push (`event`) |
| `notify.sh` | modem | Sends a notification via Home Assistant (or email), rate limited |
| `sms_email_forward.sh` | modem | Reads SMS: executes commands, forwards the others as notifications |
| `remote_update.sh` | modem | `UPDATE` / `RUN` / `ROLLBACK`: download, hash check, backup, rollback |
| `publish_update.sh` | computer | Builds an update or one-off script, uploads it to Home Assistant, prints the SMS to send |
| `adb_via_wifi.sh` | computer | Enables ADB by joining the modem Wi-Fi briefly (when the USB network is not usable) |
| `diag_traffic.sh` | modem | Who uses mobile data: interface counters and connection table over an interval |
| `homeassistant/r216z_package.yaml` | Home Assistant | Package with the webhook sensors and the notification automation |
| `local.env.example` | computer | Template for `local.env` (personal settings, not in git) |

## Installation (macOS)

Requirements: `brew install --cask android-platform-tools` (adb); curl is preinstalled.
The modem admin password must be the default `admin`.

1. Connect the modem via USB. macOS gets an address on the modem network (`192.168.0.x`) through
   the USB network interface; if not, join the modem Wi-Fi (or use `adb_via_wifi.sh`).
2. `cd R216-Z_patch && ./R216-Z_patch_macos.sh` and answer the questions: reconnect script, SSH mode,
   SMS command PIN and allowed numbers, data alert, Home Assistant URL (a webhook id is generated),
   daily reboot, APN list, battery watchdog.
3. The installer writes `homeassistant/r216z_package.local.yaml` (with the real webhook id, ignored
   by git): copy it to Home Assistant `/config/packages/` and restart Home Assistant.
   Replace `notify.notify` in the automations with your notifier.
4. Reboot the modem when asked.

Other modes:

```sh
./R216-Z_patch_macos.sh adb                 # only enable ADB (maintenance)
./R216-Z_patch_macos.sh daily-reboot 4      # daily reboot after 04:00 (or: off)
./R216-Z_patch_macos.sh remove              # uninstall
```

ADB can also be enabled with three HTTP calls, which is what the `adb` mode does:
`LOGIN` → `LOGIN_EXCLUSIVE` → `USB_MODE_SWITCH usb_mode=6` on `/goform/goform_set_cmd_process`.
The USB mode resets at every reboot.

## Configuration: `/etc/ppp_reconnect.conf` on the modem

Written by the installer, sourced by all scripts. Main options (defaults in `ppp_reconnect.sh`):

| Option | Default | Meaning |
|---|---|---|
| `INTERNET_ERROR_REBOOT_AT` | `3` | Reboot after this many failed internet checks (one every 5 min) |
| `DAILY_REBOOT`, `DAILY_REBOOT_OFFSET` | `0` | Daily reboot and its time (seconds after midnight UTC) |
| `SSH_MODE` | `off` | `off`, `lan` (only from `LAN_SUBNET`) or `all` |
| `DATA_ALERT_GB` | `0` | Notify once a month when monthly traffic reaches this many GB |
| `SMS_CMD_PIN`, `SMS_CMD_NUMBERS` | empty | Enables SMS commands; allowed sender numbers (international format) |
| `HA_HOST`, `HA_PORT`, `HA_WEBHOOK_ID`, `HA_TLS_OPTS` | empty | Home Assistant endpoint (pushes disabled without `HA_WEBHOOK_ID`) |
| `HA_PUSH_SEC` | `900` | Push interval in seconds |
| `LAN_RST_INVALID` | `1` | Answer packets of dead LAN connections with a TCP reset (see below) |
| `DNS_FLUSH_ON_RECONNECT` | `1` | Reload the dnsmasq cache when the mobile connection or internet returns |
| `LAN_DNS_SERVER` | `1.1.1.1` | DNS server for LAN clients: their queries to the modem are redirected here (empty = firmware DNS, see below) |
| `NOTIFY_IP_CHANGE` | `0` | Notify public IP changes (noisy behind CGNAT) |
| `NOTIFY_VIA` | `ha` | `email` sends notifications by email even when Home Assistant is configured |
| `WIFI_BOUNCE_CMD` | empty | Override for the `WIFI` SMS command |

## SMS commands

Send `<PIN> <COMMAND>` from an allowed number. Replies and results arrive as notifications over
data, not as SMS (see [Notifications](#notifications-replies-over-data-never-by-sms)).
An SMS that does not start with the PIN is forwarded as a normal message.

| Command | Needs internet | Effect |
|---|---|---|
| `STATUS` | yes (kept until online) | Uptime, network, signal, IP, monthly traffic, last log lines |
| `REBOOT` | no | Reboot |
| `CONNECT` | no | Reconnect the mobile data connection |
| `WIFI` | no | Disconnect all Wi-Fi clients (`hostapd_cli deauthenticate`): they reconnect from scratch |
| `UPDATE <sha256>` | yes | Install a published update, with automatic rollback |
| `RUN <sha256>` | yes | Run a published one-off script, send back its output |
| `ROLLBACK` | no | Restore the files saved by the last `UPDATE` and reboot |

## Notifications: replies over data, never by SMS

The modem receives SMS but never sends any. Every message it produces (reboot reasons, forwarded
SMS, replies to `STATUS`, results of `UPDATE` and `RUN`, data alerts) travels over the mobile data
connection to Home Assistant, which delivers it with any notifier: WhatsApp through a gateway
integration, the Home Assistant mobile app, Telegram, email...

Why not answer by SMS:

- **cost**: outgoing SMS are often not included in data-only plans, while a notification is a few
  KB of data the plan already has;
- **length**: an SMS holds 160 characters; a `STATUS` reply with the last log lines or the output of
  a `RUN` script is a few KB;
- **one place**: the same notifier is used for alerts computed by Home Assistant itself (modem
  offline, traffic over the threshold), so everything arrives in the same chat.

How it flows:

```
 SMS "PIN STATUS" ──▶ modem: sms_email_forward.sh ──▶ notify.sh ──▶ ha_push.sh event
                                                                        │ HTTPS POST
                                                                        ▼
       phone ◀── WhatsApp / app / ... ◀── automation ◀── Home Assistant webhook <id>_evt
```

- `notify.sh` sends through Home Assistant when `HA_WEBHOOK_ID` is set, otherwise by email
  (`sendmail.conf`, the original feature); `NOTIFY_VIA=email` forces email.
- The automation in `homeassistant/r216z_package.yaml` calls `notify.notify`: point it to your
  notifier (e.g. a WhatsApp gateway's notify service) and the messages reach your phone.
- Without internet, commands that need no reply (`REBOOT`, `CONNECT`, `WIFI`, `ROLLBACK`) are still
  executed; `STATUS` and forwarded SMS stay on the device and are processed when data is back.
- Safety nets against data waste: at most 12 notifications per hour (`notify.sh`); after a failed
  delivery, status messages wait 5 minutes and then longer, up to 1 hour, and SMS forwarding
  pauses for 15 minutes.

## Remote updates and one-off scripts

Personal settings for the helper scripts go in `R216-Z_patch/local.env` (copy `local.env.example`):
ssh alias of the Home Assistant host, container name, public URL.

```sh
./publish_update.sh ha_push.sh sms_email_forward.sh   # update: these files go to /etc/
./publish_update.sh -x change_conf.sh                 # update: run a snippet (e.g. a sed on the conf)
./publish_update.sh -r diagnose.sh                    # one-off script, output comes back
```

The script uploads the file to Home Assistant `/config/www/r216z/` (served as `/local/r216z/`),
checks that the public URL serves exactly that file and prints the SMS to send, e.g.
`PIN UPDATE 24f0710a347e00a5` (first 16 hex digits of the sha256).

On the modem (`remote_update.sh`):

- **UPDATE**: download over HTTPS, refuse unless the sha256 matches, syntax check, back up the patch
  files to `/etc/r216z_backup`, run the payload (files are written as `.new`, checked, then moved
  into place), restart the main loop, then wait for a successful Home Assistant push. No push within
  30 minutes: restore the backup and reboot. The result is notified either way.
- **RUN**: download, hash check, run as root for at most 5 minutes, notify the last 3000 bytes of output.

**Security model.** The SMS (allowed number + PIN) authorizes, the hash guarantees the content:
whoever can change the file on the web server still cannot get a different file executed. Files in
`/local` are public, so **never publish secrets** (`publish_update.sh` refuses `.conf` files).
The modem's OpenSSL (1.0.0f, TLS 1.0 only) cannot verify the server certificate chain and continues
anyway: integrity of executed code relies on the hash, not on TLS. Phone numbers can be spoofed by
some SMS services, which is why the PIN is required too.

## Home Assistant

`homeassistant/r216z_package.yaml` defines trigger-based template sensors fed by the webhook
(online, internet, last contact, operator, network type, band, cell, signal, RSRP/RSRQ/SNR/RSSI,
public IP, monthly traffic, traffic since boot, uptime, internet errors, last reboot reason,
connected clients with their open connections, battery with charging flag, SoC and radio
temperatures) and automations for offline, reboot and messages from the modem
(`<webhook id>_evt`). Home Assistant answers `200` to unknown webhooks too, so a push right after a
Home Assistant restart can be lost silently.

Useful additions built on top of it: a `utility_meter` aligned to the SIM plan period, a
`derivative` of the traffic since boot to estimate the monthly consumption, alerts on thresholds.

### Screenshots

From the Home Assistant instance this runs on (Italian UI), with personal data masked.

<table>
<tr>
<td width="38%" valign="top"><img src="docs/ha-modem-card.png" alt="Modem section of the Home Assistant dashboard"></td>
<td valign="top">

**Dashboard section** built on the sensors: online state with operator, network type and internet
check; signal bars with RSRP and SNR; traffic in the SIM plan period against the threshold, with
the projection at renewal; connected clients; band and cell; battery; last reboot reason;
48 h of RSRP and SNR; 72 h of traffic and projection.

The jump at the end of the signal graphs is the modem being carried out of the underground garage:
from about -124 to -108 dBm.

</td>
</tr>
</table>

**History over three days**: the modem stays connected the whole time while the wallbox (`Status`)
drops out of its cloud for hours ("Non disponibile" = unavailable); meanwhile the modem moves between
LTE band 20 and other bands with RSRP around -120/-126 dBm. This is the kind of evidence that showed
the wallbox outages were not caused by the modem going offline.

![History of modem online state, wallbox status, band and RSRP](docs/ha-history.png)

## Data usage

Measured on the device behind Cloudflare: one push is ~6.1 KB, mostly TLS handshake and certificate
chain. `ha_push.sh` reuses the TLS session ID when possible (`-no_ticket`, Cloudflare does not resume
TLS 1.0 tickets); about 3 of 10 pushes resume, average ~5.2 KB.

| `HA_PUSH_SEC` | Per month |
|---|---|
| 900 (15 min) | ~16 MB |
| 300 (5 min) | ~45 MB |
| 60 (1 min) | ~225 MB |

Plus the internet check every 5 minutes (`icanhazip.com`, a few hundred bytes).

## Changes to the reconnect script

- **Daily reboot loop fixed**: without network time the device boots in 1980/2012, the reboot time
  stayed 0 and the device rebooted ~5 minutes after every boot. The daily reboot now waits for a valid clock.
- **Email/notification backoff** (5 min doubling up to 1 h) instead of retrying every 5 seconds,
  plus a hard limit of 12 notifications per hour in `notify.sh`.
- **Ping fallback**: when both HTTP checks fail but `PING_HOSTS` answer, it is not an internet error.
- **SSH** is closed by default (`SSH_MODE=off`), or limited to the LAN.
- **Dead LAN connections get a TCP reset**: after a mobile reconnect the NAT entries are gone and
  the firmware silently drops (`DROP ... state INVALID`) the packets of the old connections, so
  clients wait for their own long timeouts. A `REJECT --reject-with tcp-reset` rule makes them
  reconnect at once.
- **DNS cache reload** (`killall -HUP dnsmasq`) when the network returns.
- **DNS of LAN clients sent to a public resolver** (`LAN_DNS_SERVER`), see the wallbox case below.
- Log in RAM (`/var/log/ppp_reconnect.log`, rotated), reboot reason kept across reboots.

## Notes from running it

- **The firmware fakes "no such name" DNS answers**, and that kept the wallbox offline for hours.
  The wallbox (a Tuya/Smart Life white-label charger) connects to `m3eu.lifeaiot.com` (MQTT, 8883)
  and `a3eu.lifeaiot.com` (HTTPS). The operator's DNS answered "no such name" for them, and the
  modem firmware (most likely its `http_redirect` module) rewrote that answer, for LAN clients only,
  into fake private addresses (`192.168.50.2`, `192.168.50.1`). The wallbox then retried those
  unreachable addresses with growing waits instead of failing over. Asked through Cloudflare from the
  modem, the same names resolved to the real servers and the wallbox was back within seconds.
  How it was found: `RUN` scripts capturing the client's connections (`SYN_SENT` to `192.168.50.x`)
  and its DNS traffic with the `tcpdump` present on the device. Lesson: when a device on the modem
  stays offline, look at what its DNS answers are, not only at the signal.
- **LEDs off does not mean off**: the LEDs turn off after a while to save power. A long press of the
  power button then turns the device off. Check the last contact in Home Assistant first.
- **Battery**: a worn battery keeps the device off after a reboot or a power cut; a bad USB cable
  can also prevent charging. On battery only, the device suspends (the log shows `Device resumed`).
  Battery temperature is only read by `zte_topsw_temp_protect` via the charger chip (`/dev/mp2617`):
  above the limit it throttles the CPU and after 30 minutes shuts down. SoC (`tsens*`) and radio
  amplifier (`pa_therm*`) temperatures are in `/sys/class/thermal` and are pushed.
- **Underground**: concrete and a metal door cost ~13–15 dB (RSRP -124 inside, -111 outside here).
  The modem then falls back between LTE band 20, band 3 and WCDMA 900. Do not lock a band with a
  signal this weak: without fallback the device would just stay offline.
- **CGNAT**: the public IP seen by a check site changes at almost every request; it says nothing about
  the connection of the clients.
- **Starting the loop over adb**: background processes die with the `adb shell` session; use
  `setsid sh -c 'sh /etc/ppp_reconnect.sh </dev/null >/dev/null 2>&1 &'`. And do not run
  `pkill -f "sh /etc/ppp_reconnect.sh"` inside the same `adb shell '...'` string: it matches and
  kills that shell too.
- Useful tools present on the device: `openssl` (s_client, dgst), `hostapd_cli`, `iptables` with
  `conntrack` and `REJECT`, `setsid`, `timeout`, `sha256sum`.

---

## Original README (cosote/R216-Z)

(original title: R216-Z)
Reconnect for Vodafone R216-Z (ZTE MF910)

As I couldn't find any usefull information how to fix this Vodafone R216-Z bug, that network connection is not initiated automatically, I've created a small tool to push 2 scripts onto the device to fix that. Now, after reboot or resuming from sleep, internet connection is immediately established. 
Thx @umbe1987, the linux script is great - I just need to merge the recent changes into it:
I've updated the script to also reboot the device, if no internet connection is available for longer period (~45 Minutes after reboot or ~15 Minutes if it had once internet) - thx @fazio91 for that fix on a related matter.
I had another issue that internet after 2-3 days of constant use stopped working: mobile connect was established (LED on), WiFi also, IP all good, but internet was not accessible - only rebooting device fixed the issue...
Thx to @1ras, I've also added the update of apn_list database with Telekom, Telefonica, o2 and 1&1. This should make the original re-connect script opsolete, you can choose.

SMS to email forwarding feature is now also available (tested just with Gmail).

Today, Oct. 26. 2026 I had a power loss and realized that the device didn't come back online. Problem was the battery... it was dead and had no charge, no capacity after many years being always on power supply. So, I've dismantled the thing, remove the battery, soldered a 1N4148 diode between USB 5V+ and the battery red cable (marked/black side of diode to the 5V+ USB power pin) and all is working again 😂. Ok, I've also shorted the power button with a peace of plastic, so when ever the device gets power, it always turns on 😊.

Donations are welcome :)<br>
[![Donate](https://www.paypalobjects.com/en_US/i/btn/btn_donate_SM.gif)](https://www.paypal.com/cgi-bin/webscr?cmd=_s-xclick&hosted_button_id=83VK6A6D3MCRS&source=url)

### Installation
Just USB connect the R216-Z to your Windows computer, connect to it's WLAN and launch R216-Z_patch.bat <a href="https://github.com/cosote/R216-Z/archive/refs/tags/R216-Z_patch_v0.2.zip"><img valign="bottom" src="https://img.shields.io/github/downloads/cosote/R216-Z/total"></a> to push the patch to the device.
With R216-Z_patch.bat remove, you can un-install the patch again. Ensure you have setup **admin** as your administrative password of the R216-Z device (that is the default password).

The script runs as a background process on the R216-Z device and checks every 5 Seconds if it was rebootet or resumed from sleep and initiates then CONNECT_NETWORK command if it is disconnected. Please reboot the R216-Z device after you've pushed it.
It also checks every 2 Minutes for network connection and initiates a connect, if not connected. If internet becomes unavailable for 15 Minutes, the device reboots (or every 45 Minutes, when it never had internet access since boot).

### Additional information and links
Drivers for R216-Z can be found here: [2015010810282162.zip](http://download.pcdcdn.com/download.php?file=f0ccf6b7e75ec4c92e651dfbef4e3951) but should not be required for the patch tool.
You can also ssh into the device with 'root' and password 'zte9x15'.

I've not updated my Vodafone Verion 4.0 devices (QPST tool should work, or adb reboot bootloader, but didn't get any further... any additional detailed information would be helpful), but please find here some links about Vodafone R216-Z device:
- Firmware 4.1 from vodafone.nl (couldn't install though, but thx @1ras for your comments and the super cool DB patch, I've added that to this tool)
  - https://www.vodafone.nl/content/dam/vodafone/downloads/software/r216_z_mobilewifi_firmware_v4.1.exe (https://www.vodafone.nl/zakelijk/support/business-services/software-en-downloads)
- Debranding firmware (unverified!) or updating/reverting to Version 4.2, 4.0...
  - Flash tool: https://3ginfo.ru/downloads1739.html, https://forum.gsmhosting.com/vbb/f844/zte-mf910-firmware-flasher-2156390/
  - Firmware 4.0 with instructions: https://drive.google.com/file/d/1HUKdVe7-za2PC2JwXXMAwDCBq1cGPQYF, https://firmwarefile.com/zte-r216-z
  - https://3ginfo.ru/download116.html
  - https://forum.gsmhosting.com/vbb/f695/answered-cannot-find-r216-mf910-debranding-fw-2275125/#post13694461
  - https://firmware.gem-flash.com/index.php?a=downloads&b=folder&id=19223
  - https://firmwarefile.com/zte-r216-z
  - https://firmwaredrive.com/index.php?a=downloads&b=folder&id=25798
  - https://firmwaredrive.com/index.php?a=downloads&b=folder&id=36785
- Device source code
  - http://download.ztedevices.com/device/global/support/opensource/7/109/Vodafone_R216-Z_opensource_code.tar.gz
  - http://download.ztedevices.com/device/global/support/opensource/7/20170415_01/Vodafone_R216-ZV4.3_opensource_code.tar.gz
  - http://download.ztedevices.com/device/global/support/opensource/7/20181025_01/Vodafone_R216-ZV4.4_opensource_code.tar
- https://github.com/kristrev/zte-mf910-scripts
- https://kristrev.github.io/2016/07/21/making-the-zte-mf910-play-nice
- https://wiki.archlinux.org/index.php/ZTE_MF_823_(Megafon_M100-3)_4G_Modem
- https://www.pentestpartners.com/security-blog/zte-mf910-an-end-of-life-router-running-lots-of-vivacious-hidden-code/
- https://github.com/pentestpartners/defcon27-4grouters
- https://www.lteforum.at/mobilfunk/sms-kodierung-bei-zte-usb-modem.5219/
- https://www.rbit.at/wordpress/uncategorized/zte-modem-mf831-telnet-ssh-zugang/
- https://blog.hqcodeshop.fi/archives/255-ZTE-MF910-Wireless-Router-reviewed.html
- https://4pda.to/forum/index.php?showtopic=665736
