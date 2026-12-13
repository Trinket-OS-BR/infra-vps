# Ajustes da plataforma, carregados pelo Kiwi a partir de tcms_settings_dir (ver compose.yaml).
import os

# O TLS termina no Caddy, que manda X-Forwarded-Proto; o nginx do contêiner repassa o cabeçalho ao Django.
SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")

# Só a réplica local (sem Caddy, em http://localhost:4137) desliga o redirecionamento e os cookies Secure.
SECURE_SSL_REDIRECT = os.environ.get("KIWI_SSL_REDIRECT", "true").lower() == "true"
CSRF_COOKIE_SECURE = SESSION_COOKIE_SECURE = SECURE_SSL_REDIRECT

CSRF_TRUSTED_ORIGINS = [o.strip() for o in os.environ.get("KIWI_CSRF_TRUSTED_ORIGINS", "").split(",") if o.strip()]
