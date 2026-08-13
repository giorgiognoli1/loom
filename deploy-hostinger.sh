#!/usr/bin/env bash
# ================================================================
# deploy-hostinger.sh
# Script di deploy per Cap (Loom clone) su VPS Hostinger
# Esegui come root sul server: bash deploy-hostinger.sh
# ================================================================
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log()    { echo -e "${GREEN}[✓]${NC} $1"; }
warn()   { echo -e "${YELLOW}[!]${NC} $1"; }
info()   { echo -e "${BLUE}[→]${NC} $1"; }
error()  { echo -e "${RED}[✗]${NC} $1"; exit 1; }
divider(){ echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"; }

DOMAIN="loom.astrak.it"
S3_DOMAIN="s3.loom.astrak.it"
INSTALL_DIR="/opt/cap"
REPO_URL="https://github.com/giorgiognoli1/loom.git"
EMAIL_CERTBOT="giorgiognoli1@gmail.com"  # cambia con la tua email

divider
echo -e "${BLUE}  Cap (Loom Clone) — Deploy su Hostinger VPS${NC}"
echo -e "${BLUE}  Dominio: ${DOMAIN}${NC}"
divider

# ── 1. Prerequisiti ────────────────────────────────────────────
info "Verifica prerequisiti..."

if ! command -v docker &>/dev/null; then
    error "Docker non trovato. Installalo prima con: curl -fsSL https://get.docker.com | sh"
fi
log "Docker $(docker --version | awk '{print $3}' | tr -d ',')"

if ! command -v docker compose &>/dev/null && ! docker compose version &>/dev/null 2>&1; then
    warn "docker compose plugin non trovato, provo docker-compose..."
    if ! command -v docker-compose &>/dev/null; then
        error "docker compose non trovato. Aggiorna Docker o installa docker-compose."
    fi
    COMPOSE_CMD="docker-compose"
else
    COMPOSE_CMD="docker compose"
fi
log "Compose: $COMPOSE_CMD"

if ! command -v nginx &>/dev/null; then
    info "Installo nginx..."
    apt-get update -qq && apt-get install -y -qq nginx
    log "Nginx installato"
fi

if ! command -v certbot &>/dev/null; then
    info "Installo certbot..."
    apt-get update -qq && apt-get install -y -qq certbot python3-certbot-nginx
    log "Certbot installato"
fi

# ── 2. Crea rete Docker "proxy" (condivisa con altri servizi) ──
info "Verifico rete Docker 'proxy'..."
docker network inspect proxy &>/dev/null || {
    docker network create proxy
    log "Rete 'proxy' creata"
}
log "Rete 'proxy' OK"

# ── 3. Clona / aggiorna il repo ───────────────────────────────
info "Aggiorno il repository in ${INSTALL_DIR}..."
if [ -d "$INSTALL_DIR/.git" ]; then
    cd "$INSTALL_DIR"
    git pull origin main
    log "Repository aggiornato"
else
    git clone "$REPO_URL" "$INSTALL_DIR"
    cd "$INSTALL_DIR"
    log "Repository clonato"
fi

# ── 4. File .env ──────────────────────────────────────────────
divider
if [ ! -f "$INSTALL_DIR/.env" ]; then
    warn "File .env non trovato!"
    info "Copio il template in ${INSTALL_DIR}/.env"
    cp "$INSTALL_DIR/.env.hostinger.example" "$INSTALL_DIR/.env"

    echo ""
    echo -e "${YELLOW}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${YELLOW}  AZIONE RICHIESTA: configura il file .env${NC}"
    echo -e "${YELLOW}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""
    echo "  Genera i segreti con:"
    echo "    openssl rand -hex 32   (per NEXTAUTH_SECRET, DATABASE_ENCRYPTION_KEY, MEDIA_SERVER_WEBHOOK_SECRET)"
    echo "    openssl rand -hex 16   (per le password)"
    echo ""
    echo "  Poi modifica il file:"
    echo "    nano ${INSTALL_DIR}/.env"
    echo ""
    echo "  E rilancia questo script."
    echo ""
    exit 0
else
    log "File .env trovato"
fi

# Verifica variabili obbligatorie
source "$INSTALL_DIR/.env"
for VAR in CAP_URL S3_PUBLIC_URL NEXTAUTH_SECRET DATABASE_ENCRYPTION_KEY MYSQL_PASSWORD MINIO_ROOT_USER MINIO_ROOT_PASSWORD; do
    if [ -z "${!VAR:-}" ] || [[ "${!VAR}" == *"CAMBIA"* ]]; then
        error "Variabile '${VAR}' non impostata o non modificata nel file .env"
    fi
done
log "Variabili .env verificate"

# ── 5. Nginx — configurazione siti ────────────────────────────
divider
info "Configuro Nginx..."

cp "$INSTALL_DIR/nginx/loom.astrak.it.conf" "/etc/nginx/sites-available/loom.astrak.it"

if [ ! -L "/etc/nginx/sites-enabled/loom.astrak.it" ]; then
    ln -s "/etc/nginx/sites-available/loom.astrak.it" "/etc/nginx/sites-enabled/loom.astrak.it"
fi

# Testa la configurazione senza SSL prima (commenta i blocchi SSL se non ancora presenti)
if ! nginx -t &>/dev/null; then
    warn "Nginx test fallito con SSL — creo config temporanea HTTP-only per Certbot"
    cat > /etc/nginx/sites-available/loom.astrak.it << 'TMPNGINX'
server {
    listen 80;
    server_name loom.astrak.it s3.loom.astrak.it;
    location /.well-known/acme-challenge/ { root /var/www/certbot; }
    location / { return 200 "ok"; add_header Content-Type text/plain; }
}
TMPNGINX
fi

nginx -t && systemctl reload nginx
log "Nginx configurato e ricaricato"

# ── 6. Certificato SSL con Certbot ───────────────────────────
divider
info "Verifico certificato SSL per ${DOMAIN} e ${S3_DOMAIN}..."

CERT_PATH="/etc/letsencrypt/live/${DOMAIN}/fullchain.pem"
if [ ! -f "$CERT_PATH" ]; then
    info "Richiedo certificato Let's Encrypt..."
    certbot certonly --nginx \
        -d "$DOMAIN" -d "$S3_DOMAIN" \
        --email "$EMAIL_CERTBOT" \
        --agree-tos --non-interactive \
        --redirect
    log "Certificato SSL ottenuto"
else
    info "Certificato già presente (scade: $(openssl x509 -noout -enddate -in "$CERT_PATH" | cut -d= -f2))"
fi

# Ora installa la config Nginx completa con SSL
cp "$INSTALL_DIR/nginx/loom.astrak.it.conf" "/etc/nginx/sites-available/loom.astrak.it"
nginx -t && systemctl reload nginx
log "Nginx con SSL attivo"

# Rinnovo automatico
(crontab -l 2>/dev/null | grep -q certbot) || {
    (crontab -l 2>/dev/null; echo "0 3 * * * certbot renew --quiet && systemctl reload nginx") | crontab -
    log "Rinnovo automatico SSL configurato (cron alle 03:00)"
}

# ── 7. Avvio container Docker ────────────────────────────────
divider
info "Avvio i container Cap..."

cd "$INSTALL_DIR"
$COMPOSE_CMD -f docker-compose.hostinger.yml --env-file .env pull
$COMPOSE_CMD -f docker-compose.hostinger.yml --env-file .env up -d

log "Container avviati"

# ── 8. Port forwarding Nginx → container ─────────────────────
# Aggiungi i port binding locali all'Nginx (cap-web espone internamente)
# La docker network "proxy" non è necessaria se usi 127.0.0.1
# Verifichiamo che la porta 3000 sia in ascolto
sleep 10
if ss -tlnp | grep -q ':3000'; then
    log "cap-web in ascolto su porta 3000"
else
    warn "cap-web non ancora pronto su porta 3000 — potrebbe impiegare fino a 2 min"
fi

# ── 9. Riepilogo finale ───────────────────────────────────────
divider
echo ""
echo -e "${GREEN}  ✅ Deploy completato!${NC}"
echo ""
echo -e "  🌐 App:     ${BLUE}https://${DOMAIN}${NC}"
echo -e "  🗄️  MinIO:   ${BLUE}https://${S3_DOMAIN}${NC}"
echo -e "  📦 Dir:     ${INSTALL_DIR}"
echo ""
echo "  Comandi utili:"
echo "    docker compose -f ${INSTALL_DIR}/docker-compose.hostinger.yml logs -f cap-web"
echo "    docker compose -f ${INSTALL_DIR}/docker-compose.hostinger.yml ps"
echo "    docker compose -f ${INSTALL_DIR}/docker-compose.hostinger.yml restart cap-web"
echo ""
divider

# ── 10. Mostra OTP nei log se email non configurata ──────────
source "$INSTALL_DIR/.env"
if [ -z "${RESEND_API_KEY:-}" ]; then
    warn "Email non configurata: i codici OTP appariranno nei log."
    echo "  Per vederli: docker logs cap-web -f | grep 'VERIFICATION CODE'"
fi
