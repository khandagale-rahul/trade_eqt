# Nginx Configuration for TradeEqt

This guide covers setting up Nginx with SSL termination for rails-zero.in.

## Problem: SSL Certificate Chicken-and-Egg

You can't get an SSL certificate without a working web server, but you can't configure a working HTTPS server without the certificate.

**Solution**: Two-stage configuration approach.

---

## Stage 1: HTTP-Only Configuration (for SSL certificate generation)

### Step 1: Create certbot webroot directory

```bash
sudo mkdir -p /var/www/certbot
sudo chown -R www-data:www-data /var/www/certbot
```

### Step 2: Create HTTP-only Nginx configuration

Create `/etc/nginx/sites-available/trade_eqt`:

```nginx
upstream puma_trade_eqt {
  server unix:///var/www/trade_eqt/shared/tmp/sockets/puma.sock fail_timeout=0;
}

# HTTP server (for initial SSL certificate generation)
server {
  listen 80;
  listen [::]:80;
  server_name rails-zero.in www.rails-zero.in;

  # Document root
  root /var/www/trade_eqt/current/public;

  # ACME challenge directory for Let's Encrypt
  location /.well-known/acme-challenge/ {
    root /var/www/certbot;
  }

  # Client body size
  client_max_body_size 100M;

  # Try to serve static files directly, otherwise pass to Puma
  try_files $uri/index.html $uri @puma;

  # Health check endpoint
  location = /up {
    access_log off;
    return 200 "OK\n";
    add_header Content-Type text/plain;
  }

  # Puma upstream
  location @puma {
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header Host $http_host;
    proxy_redirect off;
    proxy_pass http://puma_trade_eqt;

    # WebSocket support
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
  }

  # Rails assets (caching)
  location ~* ^/assets/ {
    gzip_static on;
    expires max;
    add_header Cache-Control public;
  }

  # Error pages
  error_page 500 502 503 504 /500.html;
  location = /500.html {
    root /var/www/trade_eqt/current/public;
  }
}
```

### Step 3: Enable the site and test

```bash
# Enable the site
sudo ln -s /etc/nginx/sites-available/trade_eqt /etc/nginx/sites-enabled/

# Test configuration
sudo nginx -t

# Reload Nginx
sudo systemctl reload nginx
```

### Step 4: Obtain SSL certificate

**Important**: Make sure your domain DNS is pointing to your server IP before running this.

```bash
# Obtain certificate using webroot method (nginx keeps running)
sudo certbot certonly --webroot -w /var/www/certbot -d rails-zero.in -d www.rails-zero.in
```

Follow the prompts:
- Enter your email address
- Agree to terms
- Certificate will be saved to `/etc/letsencrypt/live/rails-zero.in/`

### Step 5: Verify certificate was created

```bash
sudo ls -la /etc/letsencrypt/live/rails-zero.in/
```

You should see:
- `fullchain.pem` - Full certificate chain
- `privkey.pem` - Private key
- `cert.pem` - Certificate only
- `chain.pem` - Chain only

---

## Stage 2: Full HTTPS Configuration

After SSL certificate is successfully obtained, replace the Nginx configuration with the full HTTPS version.

### Update /etc/nginx/sites-available/trade_eqt

Replace the entire content with:

```nginx
upstream puma_trade_eqt {
  server unix:///var/www/trade_eqt/shared/tmp/sockets/puma.sock fail_timeout=0;
}

# Redirect HTTP to HTTPS
server {
  listen 80;
  listen [::]:80;
  server_name rails-zero.in www.rails-zero.in;

  # ACME challenge for Let's Encrypt renewal (keep this!)
  location /.well-known/acme-challenge/ {
    root /var/www/certbot;
  }

  # Redirect all other HTTP traffic to HTTPS
  location / {
    return 301 https://$server_name$request_uri;
  }
}

# HTTPS server
server {
  listen 443 ssl http2;
  listen [::]:443 ssl http2;
  server_name rails-zero.in www.rails-zero.in;

  # Document root
  root /var/www/trade_eqt/current/public;

  # SSL certificates (Let's Encrypt)
  ssl_certificate /etc/letsencrypt/live/rails-zero.in/fullchain.pem;
  ssl_certificate_key /etc/letsencrypt/live/rails-zero.in/privkey.pem;

  # SSL configuration
  ssl_protocols TLSv1.2 TLSv1.3;
  ssl_prefer_server_ciphers on;
  ssl_ciphers 'ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:DHE-RSA-AES128-GCM-SHA256:DHE-RSA-AES256-GCM-SHA384';
  ssl_session_cache shared:SSL:10m;
  ssl_session_timeout 10m;
  ssl_session_tickets off;

  # HSTS (HTTP Strict Transport Security)
  # Uncomment after verifying HTTPS works correctly
  # add_header Strict-Transport-Security "max-age=31536000; includeSubDomains; preload" always;

  # Security headers
  add_header X-Frame-Options "SAMEORIGIN" always;
  add_header X-Content-Type-Options "nosniff" always;
  add_header X-XSS-Protection "1; mode=block" always;

  # Client body size (adjust as needed for file uploads)
  client_max_body_size 100M;

  # Try to serve static files directly, otherwise pass to Puma
  try_files $uri/index.html $uri @puma;

  # Health check endpoint (bypass Puma for /up)
  location = /up {
    access_log off;
    return 200 "OK\n";
    add_header Content-Type text/plain;
  }

  # Puma upstream
  location @puma {
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-Ssl on;
    proxy_set_header X-Forwarded-Port $server_port;
    proxy_set_header X-Forwarded-Host $host;
    proxy_set_header Host $http_host;
    proxy_redirect off;
    proxy_pass http://puma_trade_eqt;

    # WebSocket support
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
  }

  # Rails assets (caching with gzip)
  location ~* ^/assets/ {
    gzip_static on;
    expires max;
    add_header Cache-Control public;
  }

  # Rails packs (caching with gzip)
  location ~* ^/packs/ {
    gzip_static on;
    expires max;
    add_header Cache-Control public;
  }

  # Error pages
  error_page 500 502 503 504 /500.html;
  location = /500.html {
    root /var/www/trade_eqt/current/public;
  }
}
```

### Test and reload

```bash
# Test configuration
sudo nginx -t

# Reload Nginx
sudo systemctl reload nginx
```

### Verify HTTPS is working

```bash
# Should redirect to HTTPS
curl -I http://rails-zero.in

# Should return 200 OK with HTTPS
curl -I https://rails-zero.in
```

---

## Alternative: Standalone Mode (if app isn't deployed yet)

If you haven't deployed the application yet and Puma isn't running, you can use certbot's standalone mode:

```bash
# Stop nginx temporarily
sudo systemctl stop nginx

# Obtain certificate using standalone mode
sudo certbot certonly --standalone -d rails-zero.in -d www.rails-zero.in

# Create the full HTTPS nginx config (Stage 2 above)
sudo nano /etc/nginx/sites-available/trade_eqt

# Enable and start nginx
sudo ln -s /etc/nginx/sites-available/trade_eqt /etc/nginx/sites-enabled/
sudo nginx -t
sudo systemctl start nginx
```

---

## SSL Certificate Auto-Renewal

Certbot automatically sets up a systemd timer for renewal. Verify it:

```bash
# Check certbot timer status
sudo systemctl status certbot.timer

# Test renewal (dry run)
sudo certbot renew --dry-run
```

The renewal process will automatically use the `/.well-known/acme-challenge/` location in your HTTP server block, so **make sure that location block stays even after enabling HTTPS**.

### Manual renewal (if needed)

```bash
sudo certbot renew
sudo systemctl reload nginx
```

---

## Troubleshooting

### Check Nginx error logs
```bash
sudo tail -f /var/log/nginx/error.log
```

### Check Nginx access logs
```bash
sudo tail -f /var/log/nginx/access.log
```

### Test SSL configuration
Visit: https://www.ssllabs.com/ssltest/analyze.html?d=rails-zero.in

### Verify certificate details
```bash
sudo certbot certificates
```

### Check if certificate files exist
```bash
sudo ls -la /etc/letsencrypt/live/rails-zero.in/
```

### Test Puma socket connection
```bash
# Should return "Bad Request" (which is expected, means Puma is responding)
curl --unix-socket /var/www/trade_eqt/shared/tmp/sockets/puma.sock http://localhost/
```

---

## Important Notes

1. **Rails force_ssl**: Your `config/environments/production.rb` has `config.force_ssl = true`. This is fine because Nginx sets the `X-Forwarded-Proto` header to `https`, which Rails uses to determine if the connection is secure.

2. **Keep HTTP acme-challenge location**: Even after enabling HTTPS, keep the `/.well-known/acme-challenge/` location in the HTTP server block for certificate renewal.

3. **HSTS header**: The `Strict-Transport-Security` header is commented out initially. Enable it only after you've verified HTTPS works correctly. Once enabled, browsers will refuse to connect via HTTP for the specified duration.

4. **WebSocket support**: The configuration includes WebSocket upgrade headers, so Action Cable and other WebSocket features will work correctly.

5. **Static asset serving**: Nginx will serve Rails assets directly (faster), bypassing Puma entirely.
