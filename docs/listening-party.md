# Retrine listening party

One Go process behind Nginx serves `wss://party.retrine.app/ws` and
`GET https://party.retrine.app/healthz` (`{"status":"ok","rooms":0}` when empty).
No accounts, database, audio, Spotify credentials or durable room state.
Playback is local to each listener. Restarting the process loses every room.
Do not load-balance connections across independent instances.

## Wire contract

RFC 6455 version 13, UTF-8 JSON text, one object per message. No extensions.
Client messages, including all fragments combined, are limited to 2048 bytes
(`message_too_large`, close 1009); server rosters can be larger. Binary data
is unsupported (1003). Times are integer milliseconds, timestamps Unix UTC.
WebSocket control pings occur every 25 seconds; return control pongs. A socket
with no inbound frame for 75 seconds disconnects. Application pings measure RTT;
neither kind keeps a room active.

Client fields (besides `type`):

| type | Fields |
| --- | --- |
| create | `nickname`, optional `maxMembers` (16–32 including creator; default 32) |
| join | `nickname`, `code` and/or `roomToken` (both must match if supplied) |
| resume | `roomToken`, `memberToken` on a fresh socket, replacing the prior socket |
| ping | `seq`, `clientTimeMs` |
| sync | `roomToken`, `memberToken` and all playback fields below except `serverTimeMs` |
| leave | `roomToken`, `memberToken` |

Nickname: trim whitespace, then 1–24 Unicode code points, at most 64 UTF-8 bytes,
no controls. Room codes use eight characters from `ABCDEFGHJKLMNPQRSTUVWXYZ23456789`
as `XXXX-XXXX`; join ignores hyphens and case. `memberId` is 16 hex characters.

Playback: `seq` strictly increasing across syncs including host resumes,
`positionMs`, `durationMs`, `sentAtMs` (all nonnegative integers),
`isPlaying` (boolean), `playbackRate` (finite nonnegative number),
`trackTitle`, `artistName` (strings ≤256 bytes each; controls removed),
`trackState`, `trackUri`. For `playable`, require `^spotify:track:[A-Za-z0-9]{22}$`.
For `local_excluded`, `ad`, `unavailable` or `idle`, send `""` as the URI.
Never send local paths or personal metadata. The server adds `serverTimeMs`
at acceptance; this timestamp stays with the snapshot on join/resume.

Server fields (besides `type`):

| type | Fields |
| --- | --- |
| welcome | `roomCode`, `roomToken`, `memberId`, `memberToken`, `role`, `maxMembers`, `members`, `playback`, `serverTimeMs` |
| pong | echoed `seq`, `clientTimeMs`, plus `serverTimeMs` |
| state | `roomCode`, `members`, `playback`, `serverTimeMs` (broadcast including host) |
| members | `members` (roster changes) |
| closed | `reason`: `host_left`, `idle_timeout` or `room_closed` |
| error | `code`, `message` |

`members` is an array of `{id,nickname,role}` with role `host` or `guest`.
`playback` is null before the first sync. Errors: `invalid_message`,
`rate_limited`, `room_not_found`, `room_full`, `unauthorized`, `invalid_uri`,
`message_too_large`. A guest leave removes their seat immediately. Host leave
closes the room. A disconnected seat remains reserved for 60 seconds; if the
host does not resume, the room closes (`room_closed`). After 30 minutes without
create/join/resume/accepted sync the server broadcasts `closed` with
`idle_timeout`. Expiry runs every second.

## Trust and limits

Use anonymous nicknames. Everyone in a room sees its code, roster and playback.
The code or room token grants guest access; share privately. Each room and
member token is an independent random 128-bit bearer value (32 lowercase hex).
Keep member tokens private; possession allows session replacement. Only the
creator's authenticated seat can sync or close the room, regardless of claimed
role. Tokens are compared in constant time. Use TLS and send secrets only in
message bodies, never URLs. Do not enable request, frame or body logging.

Limits: 4096 rooms, 8192 upgraded connections, 5 messages/s per socket (burst 5),
64 frames/s (burst 128), 2 combined upgrades and entry attempts/s per IP
(burst 80). IP buckets are transient, removed after one inactive minute.
Direct runs use the peer address. The unit trusts `X-Real-IP` only from
loopback; deploy with trusted local users and Nginx overwriting that header.
Do not expose port 8742. Nginx limits upgrades and health requests separately
from the application limits, with 64 concurrent requests per IP.

## Deploy on Linux

Use a systemd host with Go ≥1.24, Nginx including `/etc/nginx/conf.d/*.conf`
inside `http`, and Certbot. Run from `party-relay/`. Record prior DNS values
and TTL, unit enabled/active status and certificate ownership before changes.
Stop if an existing vhost, port listener or target file belongs to another app.
These steps assume either a fresh install or an enabled, active previous install
using the same three paths. Schedule downtime for updates.

1. Set the A record and, **only** if IPv6 routes to this host, AAAA. Check
   `dig +short A party.retrine.app` and `dig +short AAAA party.retrine.app`.
   Stop if unresolved or any returned address is wrong. Allow inbound TCP 443.
   Check `sudo certbot certificates`; if missing use the site's automated DNS-01
   plugin or `sudo certbot certonly --manual --preferred-challenges dns -d party.retrine.app`
   (manual renewal required). Confirm the paths match the template, configure a
   renewal and reload procedure, and check validity:

   ```sh
   sudo openssl x509 -in /etc/letsencrypt/live/party.retrine.app/fullchain.pem \
     -noout -checkhost party.retrine.app -checkend 86400
   ```

2. Verify the existing Nginx config and build. On the development Mac, wrap Go
   checks with `~/.local/bin/vitrine-build-lease run --slots 1 --name "party-relay-tests" --`.
   On the Linux host run in one shell, stopping on any error:

   ```sh
   set -eu
   sudo nginx -t
   go vet ./...
   go test -race -count=1 -v ./...
   stage=$(mktemp -d)
   go build -trimpath -o "$stage/retrine-party" .
   bin=/usr/local/bin/retrine-party
   unit=/etc/systemd/system/retrine-party.service
   site=/etc/nginx/conf.d/nginx-party.retrine.app.conf
   backup=$(sudo mktemp -d /var/backups/retrine-party.XXXXXXXX)
   echo "Keep this rollback directory: $backup"
   for f in "$bin" "$unit" "$site"; do
     if sudo test -f "$f"; then sudo cp -a "$f" "$backup/"; fi
   done
   ```

3. Install, smoke-test locally, then switch the vhost. Ensure TLS 1.2/1.3 only
   on the default TLS listener too (protocol selection can precede SNI).

   ```sh
   sudo install -m 0755 "$stage/retrine-party" "$bin.new"
   sudo mv "$bin.new" "$bin"
   sudo install -m 0644 deploy/retrine-party.service "$unit"
   sudo systemctl daemon-reload
   sudo systemctl enable retrine-party
   sudo systemctl restart retrine-party
   curl --retry 3 --retry-connrefused -fsS http://127.0.0.1:8742/healthz
   sudo install -m 0644 deploy/nginx-party.retrine.app.conf "$site"
   sudo nginx -t
   sudo systemctl reload nginx
   curl -fsS https://party.retrine.app/healthz
   ```

   Expect `status: ok` and a numeric room count from both probes. Confirm
   create/join, sync and host leave through the public WebSocket before rollout.

## Rollback

Use the same `bin`, `unit`, `site` and saved `backup` paths above. Do not
reload a failing Nginx configuration. For an upgrade:

```sh
set -eu
sudo systemctl stop retrine-party
for f in "$bin" "$unit" "$site"; do
  sudo cp -a "$backup/${f##*/}" "$f"
done
sudo systemctl daemon-reload
sudo systemctl start retrine-party
curl --retry 3 --retry-connrefused -fsS http://127.0.0.1:8742/healthz
sudo nginx -t
sudo systemctl reload nginx
curl -fsS https://party.retrine.app/healthz
```

For a **first install only**, remove the new vhost before stopping the service:

```sh
set -eu
sudo rm -f "$site"
sudo nginx -t
sudo systemctl reload nginx
sudo systemctl disable --now retrine-party
sudo rm -f "$unit" "$bin"
sudo systemctl daemon-reload
```

Restore the recorded DNS records and TTL (remove newly created records), verify
both `dig` results after propagation, and remove any new dedicated firewall rule.
Only if the certificate was newly issued and no longer referenced, run
`sudo certbot delete --cert-name party.retrine.app`. No room data can be recovered.
