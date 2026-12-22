FROM alpine:latest
RUN apk add --no-cache privoxy
RUN printf 'listen-address 0.0.0.0:8118\ntoggle 1\nenable-remote-toggle 0\nenable-remote-http-toggle 0\nenable-edit-actions 0\naccept-intercepted-requests 1\nbuffer-limit 4096\nforward-socks5 / typetype-warp:1080 .\n' > /etc/privoxy/config
EXPOSE 8118
CMD ["privoxy", "--no-daemon", "/etc/privoxy/config"]
