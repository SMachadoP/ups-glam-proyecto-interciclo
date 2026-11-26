FROM nvidia/cuda:12.6.3-devel-ubuntu22.04
ENV DEBIAN_FRONTEND=noninteractive PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1 PATH=/opt/venv/bin:/usr/local/cuda/bin:$PATH
RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-dev python3-venv build-essential ca-certificates && rm -rf /var/lib/apt/lists/* && python3 -m venv /opt/venv
WORKDIR /app
COPY requirements.txt requirements-test.txt ./
RUN pip install --no-cache-dir pip==24.3.1 setuptools==75.6.0 wheel==0.45.1 && LIBRARY_PATH=/usr/local/cuda/lib64/stubs pip install --no-cache-dir -r requirements.txt -r requirements-test.txt && pip check
RUN useradd -m -u 10001 app && mkdir -p /app/runtime && chown app:app /app/runtime
COPY --chown=app:app . .
USER app
ENV RESULT_ROOT=/app/runtime
EXPOSE 5000
CMD ["gunicorn","--config","gunicorn.conf.py","app.api:create_app()"]
