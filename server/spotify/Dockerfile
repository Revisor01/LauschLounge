FROM python:3.13-alpine
RUN apk add --no-cache ffmpeg
WORKDIR /app
COPY bridge.py test_bridge.py ./
EXPOSE 8080
CMD ["python3", "-u", "bridge.py"]
