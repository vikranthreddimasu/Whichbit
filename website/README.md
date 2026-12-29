# Whichbit website

The public directory is a static site with no dependencies or analytics. Preview with `python3 -m http.server 8080 --bind 127.0.0.1 --directory public` from this folder.

Production uses an assets-only Cloudflare Worker. The maintainer runs `cf deploy ./public --dry-run` and then `cf deploy ./public` from here using the signed-in cf CLI (tested with 1.4.0). Forks should change the Worker name, domains, redirect, canonical URL and GitHub links before deploying.

## Desktop tour

From the repository root, run `scripts/tour` on a Retina Mac with cwebp installed. It renders the real SwiftUI workspace with a scripted fictional field study in isolated AppKit windows at 1512 × 982 points. It exports seven views per theme at 3024 × 1964 pixels and refreshes preview.png. The tour uses prepared replies and a simulated [Inkling 2 Mini](https://ollama.com/library/inkling-2-mini) selection. It does not run inference. Never substitute personal notebooks.

## Publishing

Update the download URLs, release link, version, asset query strings and signing disclosure. Check both themes, small screens and the enlarged preview. Publish only after validating the GitHub downloads. The legacy address uses the separate redirect Worker in the redirect folder.
