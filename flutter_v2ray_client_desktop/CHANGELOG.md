## 1.7.1

- Remove the extra 3-second wait before starting the Linux VPN/TUN tunnel.
- Run Windows sing-box in the same elevated process tree as the Flutter app (`requireAdministrator`).
- Harden VPN tunnel starts: clearer executable/config checks, orphan cleanup, and better error handling across platforms.

## 1.7.0

- Add Windows job object management so child processes terminate with the main app.
- Improve Windows VPN/TUN handling: keep Flutter UI non-elevated while managing elevated sing-box.
- Kill orphan Xray/sing-box processes before starting new instances (Windows, Linux, macOS).
- Gate status reporting to avoid in-flight callbacks after stop; track connection readiness for accurate duration.
- Add share-link generation from full Xray JSON configs (VLESS, VMess, Trojan, Shadowsocks, Socks, Hysteria).
- Normalize SOCKS inbound ports and rewrite insecure public VLESS addresses to private domains.
- Improve Xray config sanitization for recent core features, including public IP validation.
- Improve delay measurement process assignment/cleanup and logging for process start failures.

## 1.6.1

- Fix Linux/macOS TUN: update `tun.json` with proxy domain before starting sing-box (same as Windows).
- Fix Linux/macOS TUN: require sudo password, chmod +x cores, preserve env, log sing-box exit codes.
- Fix Linux/macOS TUN: stop root-owned sing-box via `sudo pkill` so tunnels do not linger.

## 1.6.0

- Update bundled Xray core to `26.9.9`.
- Update bundled sing-box to `1.14.0`.
- Migrate TUN DNS rules for sing-box 1.14 (`evaluate`/`match_response`, remove `independent_cache`).
- Stop emitting removed `allowInsecure` TLS option; strip it from saved configs.
- Parse share-link `pcs`/`vcn` into `pinnedPeerCertSha256` / `verifyPeerCertByName`.
- Move freedom `domainStrategy` to `streamSettings.sockopt.domainStrategy`.

## 1.5.0

- Add Hysteria URL parser and support for Hysteria protocol in V2Ray.
- Fix `allowInsecure` handling on xhttps parser.

## 1.0.4

- Update bundled Xray core to `26.6.1`.
- Update bundled sing-box to `1.13.12`.

## 0.0.1

- TODO: Describe initial release.
