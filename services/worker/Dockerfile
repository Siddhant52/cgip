# ---- Stage 1: build dependencies ----
FROM python:3.11-slim AS builder

WORKDIR /build

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
 && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .

# CPU-only torch/torchvision (CUDA wheels avoid karne ke liye)
RUN pip install --upgrade pip \
 && pip install --no-cache-dir \
      --index-url https://download.pytorch.org/whl/cpu \
      torch==2.4.1 torchvision==0.19.1 \
 && pip install --no-cache-dir -r requirements.txt


# ---- Stage 2: runtime ----
FROM python:3.11-slim

WORKDIR /app

# Installed packages copy karo
COPY --from=builder /usr/local/lib/python3.11/site-packages /usr/local/lib/python3.11/site-packages
COPY --from=builder /usr/local/bin /usr/local/bin

# MobileNetV2 weights build-time par bake karo
ENV TORCH_HOME=/opt/torch
RUN python -c "import torchvision.models as m; m.mobilenet_v2(weights=m.MobileNet_V2_Weights.IMAGENET1K_V1)" \
 && ls -lh /opt/torch/hub/checkpoints/

# Non-root user
RUN useradd --create-home --shell /usr/sbin/nologin appuser \
 && chown -R appuser:appuser /app /opt/torch

COPY main.py .

USER appuser

CMD ["python", "-u", "main.py"]
