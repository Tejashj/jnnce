FROM python:3.11-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PHARMALEAD_API_URL=http://backend:8000 \
    DISCOVERY_INTERVAL_SEC=300

WORKDIR /app

COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

COPY agent.py suppression_list.json ./

CMD ["python", "agent.py", "--city", "Bengaluru", "--specialty", "Oncology", "--track", "Rx"]
