# Deploy su VPS Hostinger — loom.giorgiognoli.it

## Architettura

```
Internet → Traefik (già attivo sul VPS)
              ├── loom.giorgiognoli.it      → cap-web:3000
              ├── s3.loom.giorgiognoli.it   → minio:9000  (storage video)
              └── minio.loom.giorgiognoli.it → minio:9001 (console admin)
```

## Step 1 — DNS (nel pannello Hostinger)

Aggiungi **3 record A** su `giorgiognoli.it`:

| Tipo | Host | Valore | TTL |
|------|------|--------|-----|
| A | `loom` | `72.62.88.14` | 300 |
| A | `s3.loom` | `72.62.88.14` | 300 |
| A | `minio.loom` | `72.62.88.14` | 300 |

## Step 2 — GitHub OAuth App

1. Vai su https://github.com/settings/developers → **OAuth Apps** → **New OAuth App**
2. Compila:
   - **Application name**: `Cap Loom`
   - **Homepage URL**: `https://loom.giorgiognoli.it`
   - **Authorization callback URL**: `https://loom.giorgiognoli.it/api/auth/callback/github`
3. Copia **Client ID** e **Client Secret**

## Step 3 — Deploy sul VPS

```bash
# Dal tuo Mac, connettiti al VPS
ssh -i ~/.ssh/hostinger_giorgiognoli root@72.62.88.14

# Clona il repo
git clone https://github.com/giorgiognoli1/loom.git /opt/cap
cd /opt/cap

# Crea il file .env
cp .env.hostinger.example .env
nano .env
```

### Valori da inserire nel .env

```bash
# Genera i segreti (esegui sul VPS, copia i valori nel .env)
openssl rand -hex 32   # → NEXTAUTH_SECRET
openssl rand -hex 32   # → DATABASE_ENCRYPTION_KEY
openssl rand -hex 32   # → MEDIA_SERVER_WEBHOOK_SECRET
openssl rand -hex 16   # → MYSQL_PASSWORD
openssl rand -hex 16   # → MYSQL_ROOT_PASSWORD
openssl rand -hex 16   # → MINIO_ROOT_PASSWORD
```

### Avvia il deploy

```bash
cd /opt/cap
bash deploy-hostinger.sh
```

Lo script:
- ✅ Rileva automaticamente il nome della rete Traefik
- ✅ Verifica tutte le variabili .env
- ✅ Pull delle immagini Docker
- ✅ Avvia tutti i container
- ✅ Traefik ottiene i certificati SSL automaticamente

## Step 4 — Verifica

```bash
# Stato container
docker compose -f /opt/cap/docker-compose.hostinger.yml ps

# Log dell'app
docker logs cap-web -f

# Codici OTP (se email non configurata)
docker logs cap-web -f 2>&1 | grep -A3 "VERIFICATION CODE"
```

## Aggiornamenti futuri

```bash
cd /opt/cap
git pull
bash deploy-hostinger.sh
```

## Comandi utili

```bash
# Riavvio
docker compose -f /opt/cap/docker-compose.hostinger.yml restart cap-web

# Stop completo
docker compose -f /opt/cap/docker-compose.hostinger.yml down

# Backup database
docker exec cap-mysql mysqldump -u cap -p cap > backup_$(date +%Y%m%d).sql
```
