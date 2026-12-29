# Same image Coolify's static build pack generates for this site, plus
# `apk upgrade` so Alpine security fixes land on every build even when the
# upstream nginx:alpine tag has not been rebuilt yet (2026-12-03: libssl3
# CVE-2026-124709, libxml2 CVE-2026-11979, busybox CVE-2026-140044).
FROM nginx:alpine
RUN apk upgrade --no-cache
WORKDIR /usr/share/nginx/html/
COPY . .
RUN rm -f /usr/share/nginx/html/nginx.conf /usr/share/nginx/html/Dockerfile /usr/share/nginx/html/.dockerignore
COPY ./nginx.conf /etc/nginx/conf.d/default.conf
