# Portal de trazabilidad y tienda de Grupo Litoral Café (U7). Se construye en nube-app01 con el rol `portal`.
FROM python:3.13-slim

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app/ ./app/

# Sin privilegios dentro del contenedor
RUN useradd --system --uid 10001 portal
USER portal

EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --retries=3 \
  CMD python -c "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8080/salud', timeout=4).status == 200 else 1)"

# --forwarded-allow-ips "*": el puerto 8080 no se publica (compose.yaml.j2) y solo lo alcanza Caddy,
# que reescribe X-Forwarded-Proto; así el portal sabe si la petición llegó por HTTPS (#73).
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8080", "--proxy-headers", "--forwarded-allow-ips", "*"]
