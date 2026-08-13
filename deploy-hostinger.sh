#!/usr/bin/env bash
# ================================================================
# deploy-hostinger.sh
# Deploy di Cap (Loom clone) su VPS Hostinger con Traefik
#
# Esegui sul VPS come root:
#   cd /opt/cap && bash deploy-hostinger.sh
# ================================================================
set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
log()    { echo -e "${GREEN}[✓]${NC} $1"; }
warn()   { echo -e "${YELLOW}[!]${NC} $1"; }
info()   { echo -e "${BLUE}[→]${NC} $1"; }
error()  { echo -e "${RED}[✗]${NC} $1"; exit 1; }
divider(){ echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"; }

INSTALL_DIR="/opt/cap"
DOMAIN="loom.giorgiognoli.it"

divider
echo -e "${BLUE}  Cap (Loom Clone) — Deploy su Hostinger VPS${NC}"
echo -e "${BLUE}  Dominio: https://${DOMAIN}${NC}"
divider

# ── 1. Prerequisiti ────────────────────────────────────────────
info "Verifico Docker..."
command -v docker &>/dev/null || error "Docker non trovato."
log "Docker $(docker --version | awk '{print $3}' | tr -d ',')"

# Supporto sia 'docker compose' che 'docker-compose'
if docker compose version &>/dev/null 2>&1; then
    COMPOSE_CMD="docker compose"
elif command -v docker-compose &>/dev/null; then
    COMPOSE_CMD="docker-compose"
else
    error "docker compose non trovato. Aggiorna Docker."
fi
log "Compose: $COMPOSE_CMD"

# ── 2. Rete Traefik ────────────────────────────────────────────
info "Verifico rete Traefik..."
TRAEFIK_NET=""
for net in traefik-public traefik proxy; do
    if docker network inspect "$net" &>/dev/null; then
        TRAEFIK_NET="$net"
        break
    fi
done

if [ -z "$TRAEFIK_NET" ]; then
    error "Nessuna rete Traefik trovata (cercato: traefik-public, traefik, proxy).
Controlla il nome con: docker network ls
Poi aggiorna 'traefik-public' in docker-compose.hostinger.yml e rilancia."
fi

if [ "$TRAEFIK_NET" != "traefik-public" ]; then
    warn "Rete Traefik trovata: '$TRAEFIK_NET' (non 'traefik-public')"
    warn "Aggiorno docker-compose.hostinger.yml automaticamente..."
    sed -i "s/traefik-public/$TRAEFIK_NET/g" "$INSTALL_DIR/docker-compose.hostinger.yml"
    log "Rete aggiornata a '$TRAEFIK_NET' nel compose"
fi
log "Rete Traefik: $TRAEFIK_NET"

# ── 3. File .env ───────────────────────────────────────────────
divider
if [ ! -f "$INSTALL_DIR/.env" ]; then
    warn "File .env non trovato — creo dal template..."
    cp "$INSTALL_DIR/.env.hostinger.example" "$INSTALL_DIR/.env"
    echo ""
    echo -e "${YELLOW}  AZIONE RICHIESTA: compila il file .env${NC}"
    echo ""
    echo "  1. Genera i segreti:"
    echo "       openssl rand -hex 32   # per NEXTAUTH_SECRET"
    echo "       openssl rand -hex 32   # per DATABASE_ENCRYPTION_KEY"
    echo "       openssl rand -hex 32   # per MEDIA_SERVER_WEBHOOK_SECRET"
    echo "       openssl rand -hex 16   # per le password"
    echo ""
    echo "  2. Modifica il file:"
    echo "       nano ${INSTALL_DIR}/.env"
    echo ""
    echo "  3. Rilancia:"
    echo "       cd ${INSTALL_DIR} && bash deploy-hostinger.sh"
    echo ""
    exit 0
fi
log "File .env trovato"

# Verifica variabili obbligatorie
set -a; source "$INSTALL_DIR/.env"; set +a
MISSING=()
for VAR in CAP_URL S3_PUBLIC_URL NEXTAUTH_SECRET DATABASE_ENCRYPTION_KEY \
           MEDIA_SERVER_WEBHOOK_SECRET MYSQL_PASSWORD MYSQL_ROOT_PASSWORD \
           MINIO_ROOT_USER MINIO_ROOT_PASSWORD; do
    val="${!VAR:-}"
    if [ -z "$val" ]; then
        MISSING+=("$VAR")
    fi
done
if [ ${#MISSING[@]} -gt 0 ]; then
    error "Variabili mancanti nel .env: ${MISSING[*]}"
fi
log "Variabili .env OK"

# ── 4. DNS check ───────────────────────────────────────────────
divider
info "Verifico DNS per $DOMAIN..."
SERVER_IP=$(curl -s https://api.ipify.org 2>/dev/null || echo "")
DNS_IP=$(dig +short "$DOMAIN" 2>/dev/null | tail -1 || echo "")

if [ -n "$DNS_IP" ] && [ "$DNS_IP" = "$SERVER_IP" ]; then
    log "DNS OK — $DOMAIN → $DNS_IP"
elif [ -n "$DNS_IP" ]; then
    warn "DNS punta a $DNS_IP, IP server è $SERVER_IP"
    warn "Assicurati di aver aggiunto il record A: $DOMAIN → $SERVER_IP"
else
    warn "DNS non ancora propagato per $DOMAIN"
    warn "Aggiungi record A: $DOMAIN → $SERVER_IP nel pannello DNS"
    warn "Traefik otterrà il certificato SSL automaticamente una volta propagato"
fi

# ── 5. Pull immagini e avvio ───────────────────────────────────
divider
info "Pull delle immagini Docker..."
$COMPOSE_CMD -f "$INSTALL_DIR/docker-compose.hostinger.yml" --env-file "$INSTALL_DIR/.env" pull

info "Avvio i container..."
$COMPOSE_CMD -f "$INSTALL_DIR/docker-compose.hostinger.yml" --env-file "$INSTALL_DIR/.env" up -d

log "Container avviati"

# ── 6. Attendi che cap-web sia pronto ─────────────────────────
divider
info "Attendo che cap-web sia pronto (max 2 min)..."
for i in $(seq 1 24); do
    if docker exec cap-web wget -q -O /dev/null http://127.0.0.1:3000/ 2>/dev/null; then
        log "cap-web è pronto!"
        break
    fi
    echo -n "."
    sleep 5
done
echo ""

# ── 7. Riepilogo finale ───────────────────────────────────────
divider
echo ""
echo -e "${GREEN}  ✅ Deploy completato!${NC}"
echo ""
echo -e "  🎬 App:           ${BLUE}https://loom.giorgiognoli.it${NC}"
echo -e "  🗄️  MinIO S3:      ${BLUE}https://s3.loom.giorgiognoli.it${NC}"
echo -e "  🖥️  MinIO Console: ${BLUE}https://minio.loom.giorgiognoli.it${NC}"
echo ""
echo "  Comandi utili:"
echo "    # Vedi logs"
echo "    docker logs cap-web -f"
echo ""
echo "    # Stato container"
echo "    $COMPOSE_CMD -f $INSTALL_DIR/docker-compose.hostinger.yml ps"
echo ""
echo "    # Riavvia"
echo "    $COMPOSE_CMD -f $INSTALL_DIR/docker-compose.hostinger.yml restart cap-web"
echo ""
echo "    # Aggiorna all'ultima versione"
echo "    cd $INSTALL_DIR && git pull && bash deploy-hostinger.sh"
echo ""
divider

# OTP nei log se email non configurata
if [ -z "${RESEND_API_KEY:-}" ]; then
    warn "Email non configurata: i codici OTP per il login appariranno nei log."
    echo "  Comando per vederli:"
    echo "    docker logs cap-web -f 2>&1 | grep -A3 'VERIFICATION CODE'"
fi
