FROM alpine:latest
RUN apk add --no-cache curl docker-cli
COPY watchdog.sh /watchdog.sh
RUN chmod +x /watchdog.sh
CMD ["/watchdog.sh"]
