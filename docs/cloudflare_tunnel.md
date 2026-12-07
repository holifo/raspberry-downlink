# Cloudflare Tunnel: hide the station's IP address

With a port forward on your router (or a DuckDNS name pointing at your home), anyone who opens the
web panel from the internet sees your home's public IP address. A **Cloudflare Tunnel** avoids that:
`cloudflared` on the Pi keeps an **outgoing** connection to Cloudflare, and visitors reach the web
panel through Cloudflare's network. Your IP address isn't shown and **no router port has to be
open**.

```
visitor ──HTTPS──▶ Cloudflare ◀──outgoing tunnel── cloudflared on the Pi ──▶ nginx (127.0.0.1)
```

Things to know first:

- Cloudflare serves the HTTPS certificate, so **Cloudflare sees the pages' traffic** (including the
  admin sign-in). That is how every Cloudflare-proxied site works.
- The web panel still sees each visitor's real address (Cloudflare sends it, nginx takes it only
  from the tunnel), so the sign-in bans, Analytics and its countries keep working.
- The admin pages' "go to HTTPS" redirect is skipped for visits through the tunnel: they are HTTPS
  already.
- The web panel has had no professional security review (see [HTTPS](tls_webserver.md)). A tunnel
  hides the address; it doesn't make the panel safer to sign in to. Use a strong admin password.

## Quick tunnel (to try it, no account)

1. Set `cloudflare_tunnel` to `quick`: Admin > Settings > Web panel, or
   `python3 scripts/tools/settings.py set cloudflare_tunnel quick`.
2. Run `./install_and_upgrade.sh`. It installs `cloudflared` from Cloudflare's own apt repository
   and starts the service `rd1-cloudflared`.
3. **Admin > Security** shows the address, a random `https://<words>.trycloudflare.com/`. From SSH:
   `scripts/cloudflare.sh`.

The address **changes every time the tunnel restarts** (a reboot, an install), and Cloudflare
limits quick tunnels, so it is for trying, not for keeping.

## Named tunnel (your own domain)

You need a domain whose DNS is on Cloudflare (a free Cloudflare account is enough; DuckDNS names
can't be used).

1. Sign in at [dash.cloudflare.com](https://dash.cloudflare.com), add your domain and change its
   name servers at your registrar to the two Cloudflare gives you.
2. Go to **Zero Trust > Networks > Tunnels > Create a tunnel**, pick **Cloudflared**, give it a name
   (e.g. `station`). Cloudflare then shows an install command with a long token starting `eyJ`:
   copy it (the whole command is fine, the install keeps only the token). **Don't run that
   command on the Pi**: the install sets the service up itself.
3. In the tunnel's **Public hostname** (or **Published application routes**) tab, add one: the
   subdomain and domain you want (e.g. `station.example.com`), service type **HTTP**, URL
   `127.0.0.1:80` (your `web_port` if it isn't 80).
4. On the Pi: `./install_and_upgrade.sh` (without `-y`). Answer `named` to the Cloudflare Tunnel
   question, then the hostname and the token. An upgrade asks these once; to change them later,
   `python3 scripts/tools/settings.py setup`.
5. **Admin > Security** shows "✓ Named" with your hostname once it is connected.

The token is a secret: it is kept in `config/settings.local.yml` (not tracked by git) and in
`/etc/rd1-cloudflared/env` (readable by the station user only), never in the shell settings or on
the web panel. Anyone with it can run your tunnel; if it leaks, refresh it in the tunnel's page in
Cloudflare and answer the question again.

## Really hiding the address

The tunnel only helps when the station isn't reachable the old way as well:

- **Close the router's port forwards** to the Pi (80, 443, or another one) once the tunnel works.
- **DuckDNS** (`tls_auto`) points a public name at your home's IP: anyone who knows that name can
  look the address up. Turn `tls_auto` off and stop the DuckDNS updates when you no longer need it.
  Both can run side by side while you change over.
- Links you've shared (Discord posts' `discord_site_url`) should use the new address.

## Turning it off

Set `cloudflare_tunnel` to `off` and run the install: the service and `/etc/rd1-cloudflared` are
removed (the `cloudflared` package stays; `sudo apt purge cloudflared` removes it). The uninstall
removes the service too.

## If it doesn't connect

- `scripts/cloudflare.sh` and `journalctl -u rd1-cloudflared -n 50`.
- "Unauthorized" or "invalid token": copy the token again from the tunnel's page.
- 502 from Cloudflare: the public hostname's service must be `http://127.0.0.1:<web_port>`, not https.
