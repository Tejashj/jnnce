FROM python:3.11-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PYTHONPATH=/app

WORKDIR /app

# System dependencies for OpenCV, Tesseract OCR, XGBoost (libgomp1), and container healthcheck
RUN apt-get update && apt-get install -y --no-install-recommends \
    tesseract-ocr \
    libgomp1 \
    libgl1 \
    libglib2.0-0 \
    curl \
    && rm -rf /var/lib/apt/lists/*

COPY backend/requirements.txt /app/backend/requirements.txt
RUN pip install --no-cache-dir --upgrade pip && \
    pip install --no-cache-dir --index-url https://download.pytorch.org/whl/cpu torch>=2.2.0 && \
    pip install --no-cache-dir -r /app/backend/requirements.txt

COPY backend /app/backend

# Generate container-native ML dataset, calibrated XGBoost/SHAP, and PyTorch artifacts during build
RUN OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 python backend/ml/generate_dataset.py && \
    OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 python backend/ml/train_models.py

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
    CMD curl -f http://localhost:8000/health || exit 1

CMD ["uvicorn", "backend.main:app", "--host", "0.0.0.0", "--port", "8000"]
