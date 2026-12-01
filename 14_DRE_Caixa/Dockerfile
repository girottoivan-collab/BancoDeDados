# Aplicacao unica: API + interface web + extrator (ETL) DB2 -> PostgreSQL
FROM python:3.11-slim

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    DB2CODEPAGE=1208 \
    LANG=C.UTF-8 \
    TZ=America/Cuiaba

# libxml2 e libpam sao exigidas pelo clidriver da IBM (instalado junto com o pacote ibm_db)
RUN apt-get update \
 && apt-get install -y --no-install-recommends libxml2 libpam0g tzdata \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /srv
COPY app/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app/ /srv/
RUN useradd --system --uid 10001 dre && chown -R dre /srv
USER dre

EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/api/health', timeout=4)" || exit 1

CMD ["uvicorn", "dre.main:app", "--host", "0.0.0.0", "--port", "8000"]
