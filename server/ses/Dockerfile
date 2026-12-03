FROM python:3.12-slim
# Türkçe sesler: fahrettin (erkek), fettah (erkek), dfki (kadın). Değiştirmek için: SES=tr_TR-dfki-medium
ARG SES=tr_TR-fahrettin-medium
RUN pip install --no-cache-dir piper-tts==1.3.0 \
 && mkdir /sesler && cd /sesler \
 && python -m piper.download_voices --data-dir /sesler "$SES" \
 && mv "$SES.onnx" model.onnx && mv "$SES.onnx.json" model.onnx.json
WORKDIR /app
COPY ses.py .
RUN useradd -m ses && mkdir /onbellek && chown ses /onbellek
USER ses
EXPOSE 5000
CMD ["python", "ses.py"]
