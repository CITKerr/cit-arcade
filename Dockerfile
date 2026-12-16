FROM mcr.microsoft.com/powershell:7.5-ubuntu-22.04

ENV POWERSHELL_TELEMETRY_OPTOUT=1

WORKDIR /app
COPY server.ps1 index.html app.js styles.css ./
RUN mkdir -p /app/data && chown -R 10001:10001 /app

USER 10001:10001
EXPOSE 8765

ENTRYPOINT ["pwsh", "-NoLogo", "-NoProfile", "-File", "/app/server.ps1"]
CMD ["-BindAddress", "0.0.0.0", "-Port", "8765"]
