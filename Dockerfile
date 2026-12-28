FROM caddy:2-alpine

COPY site/ /srv/
COPY Caddyfile /etc/caddy/Caddyfile
COPY start.sh /start.sh
RUN chmod 755 /start.sh

CMD ["/start.sh"]
