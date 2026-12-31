FROM python:3.12-slim
WORKDIR /app
COPY local_relay_server.py /app/local_relay_server.py
ENV HOST=0.0.0.0
ENV PORT=8080
EXPOSE 8080
CMD ["python", "-u", "/app/local_relay_server.py"]
