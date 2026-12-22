# TypeType WARP Proxy & Watchdog Setup

Repository: https://github.com/TheRustyMatrix/typetype-warp

## Setup Instructions

1. In your `typetype-stack` directory, clone the repository and copy its files next to TypeType's `docker-compose.yml`:

```bash
git clone https://github.com/TheRustyMatrix/typetype-warp.git
cp -r typetype-warp/docker-compose.*.yml typetype-warp/warp-proxy typetype-warp/warp-watchdog .
```

To update later, run `git -C typetype-warp pull` and repeat the `cp` command.

2. Add this line to your local `.env` file (do not commit secrets or session keys):

```env
YOUTUBE_OUTBOUND_PROXY_URL=http://typetype-warp-http:8118
```

3. Build the Privoxy HTTP bridge image (`forward-socks5` and `accept-intercepted-requests 1` are required; `forward-socks5t` caused `403` errors on YouTube Innertube):

```bash
docker build --no-cache -t typetype-warp-http:local ./warp-proxy
```

4. Start the WARP stack:

```bash
docker compose -f docker-compose.yml -f docker-compose.warp.yml up -d
```

5. Make `watchdog.sh` executable and start the watchdog stack:

```bash
chmod +x warp-watchdog/watchdog.sh
docker compose -f docker-compose.yml -f docker-compose.warp.yml -f docker-compose.warp-watchdog.yml up -d
```

6. Verify IPv4 and IPv6 WARP status:

```bash
docker exec typetype-warp sh -c '
  curl -4 -sS --max-time 6 https://www.cloudflare.com/cdn-cgi/trace | grep -E "^(ip|loc|warp|visit_scheme)="
  curl -6 -sS --max-time 6 https://www.cloudflare.com/cdn-cgi/trace | grep -E "^(ip|loc|warp|visit_scheme)="
'
```

7. Verify `token-1` receives HTTP `200` on `youtubei/v1/player` through `typetype-warp-http:8118`:

```bash
docker exec typetype-stack-typetype-token-1 sh -c '
  curl -sS -m 10 -x http://typetype-warp-http:8118 -o /dev/null \
    -w "http_proxy=%{http_code} t=%{time_total}s\n" \
    -X POST -H "Content-Type: application/json" \
    -d '\''{"context":{"client":{"clientName":"MWEB","clientVersion":"2.20260101.00.00"}},"videoId":"RmkwLR17WoY"}'\'' \
    "https://www.youtube.com/youtubei/v1/player?prettyPrint=false&alt=json"
'
```
