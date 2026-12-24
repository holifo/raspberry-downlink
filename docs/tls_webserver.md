# HTTPS for the web panel

**Read this first.** The web panel has had no professional security review. Since v2.17.0 the admin
pages have basic protections (see "What protects the admin pages" below), but exposing the panel to
the internet is still at your own risk. Keep the Pi on its own network (VLAN or guest network) if
you can, change its default passwords and use a strong admin password.

Without HTTPS, the admin login travels in plain text every time you open an admin page. With HTTPS
it is encrypted, the browser shows a padlock, and the panel can be installed as a phone app with
notifications (Home tab).

To reach the panel from the internet **without showing your home's IP address** (and without
opening a router port), use a [Cloudflare Tunnel](cloudflare_tunnel.md) instead: Cloudflare then
serves the HTTPS.

## HTTPS done for you (DuckDNS)

With a free [DuckDNS](https://www.duckdns.org) name, the install gets a Let's Encrypt certificate,
renews it by itself and serves HTTPS. It uses DuckDNS's DNS check, so **no port has to be opened for
the certificate**: only the HTTPS port you want people to reach.

1. Sign in at duckdns.org, create your name (for example `mystation.duckdns.org`) and point it at
   your home's public IP (most routers can keep it updated; DuckDNS lists ways). Copy your **token**
   from the DuckDNS page.
2. Run the install:

   ```bash
   cd ~/raspberry-downlink && ./install_and_upgrade.sh
   ```

   It asks once whether you want HTTPS this way (yes accepts Let's Encrypt's
   [subscriber agreement](https://letsencrypt.org/repository/)), then for your DuckDNS name
   (`mystation` or `mystation.duckdns.org`; this is `web_server_name`), your e-mail address and the
   DuckDNS token. The token is kept in `config/settings.local.yml` (not tracked by git) and in
   `/etc/rd1-tls/duckdns.token` (readable by root only); it is never shown on the web panel.
3. Already answered "no" before, or want to change the name? Set them without the questions and
   run the install again:

   ```bash
   cd ~/raspberry-downlink
   python3 scripts/tools/settings.py set tls_auto on
   python3 scripts/tools/settings.py set web_server_name mystation.duckdns.org
   ./install_and_upgrade.sh
   ```

   (The e-mail address and token are asked by the install when they are missing.)
4. The install summary says `HTTPS : on https://mystation.duckdns.org:443` and the certificate's end
   date. The first certificate takes a minute or two (DuckDNS has to publish a check record).
5. On your router, forward an outside port to the Pi's HTTPS port (`web_tls_port`, 443). If the
   outside port is another one (say 8443), set `tls_public_port: 8443` so the redirects use it.

What changes:

- nginx serves HTTPS on `web_tls_port` with the certificate in `/etc/rd1-tls/certificates/`.
- Plain HTTP keeps working on `web_port` for the public pages (handy on your home network), but
  **the admin pages redirect to HTTPS**, so the password is never sent in plain text.
- Root's cron runs `/usr/local/sbin/rd1-tls renew` daily at 03:41. It renews when under 30 days are
  left and reloads nginx. `sudo rd1-tls status` shows the end date. The Discord alerts and the Home
  tab warn when the certificate is within ten days of running out.

Until the first certificate is there, the station stays on plain HTTP and the install summary says
`HTTPS : waiting for its certificate`; look in the Live log for the `HTTPS certificate:` line, fix the
token or name, and run the install again.

To stop: set `tls_auto: false` and run the install. The renewal job is removed; the certificate
files stay in `/etc/rd1-tls` (the uninstall removes them).

## Your own certificate

If you made a certificate yourself (for example with certbot for another domain), put it at
`/etc/letsencrypt/live/<web_server_name>/fullchain.pem` and `privkey.pem`, set `enable_tls: true`
and run the install. The station serves HTTPS once the files are there; renewing them is up to you.

## What protects the admin pages

- **Login:** `lock_admin_page`, `admin_username`, `admin_password` (8 characters or more). Without
  a password nobody can sign in. After **10 wrong sign-ins within 15 minutes** an address is banned,
  longer each time ([bans](admin_settings.md#wrong-sign-ins-and-bans)); **Admin > Security** lists them.
- **Forged requests:** every admin form carries a token of the day, signed with a random secret made on
  your station (since v1.11.2; before, it was made from the admin login), and must come from the panel's own pages; a link or a form on another site can't make your browser
  delete captures or change settings, even while you are logged in. Deleting one capture or pass is
  a form, not a link.
- **Pages:** other sites can't show the panel in a frame; no folder listings; no files starting
  with a dot; error messages go to the PHP log instead of the page.
- **Rights on the Pi:** the web server (`www-data`) may run only the commands listed in
  `/etc/sudoers.d/030_www-data-switch` and `atrm`, and only as the station's user, never as root.
