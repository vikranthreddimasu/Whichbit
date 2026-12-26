# Whichbit website

The public directory is a static site with no dependencies or analytics. Preview with `python3 -m http.server 8080 --bind 127.0.0.1 --directory public` from this folder.

Production uses an assets-only Cloudflare Worker. The maintainer runs `cf deploy ./public --dry-run` and then `cf deploy ./public` from here using a signed-in cf CLI. Forks should change the Worker name, domains, redirect, canonical URL and GitHub links before deploying.

When releasing, update the two versioned download links, release notes link and installation text. Use only the fictional notebook fixtures for images. Export the light captures for citations, studio, Flashcards and setup as lossless WebP files without metadata.

The secondary address has a separate redirect-only Worker in the redirect folder. Run the same preview and deployment commands there if the destination changes.
